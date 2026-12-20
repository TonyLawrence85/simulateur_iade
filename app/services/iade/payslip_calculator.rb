# frozen_string_literal: true

module Iade
  class PayslipCalculator # rubocop:disable Metrics/ClassLength
    Result = Struct.new(:lines, :brut_total, :cotisations_total, :net_social,
                        :net_avant_pas, :net_paye, :errors, :warnings, keyword_init: true)

    REQUIRED = %i[mois_paie statut grade echelon quotite departement_code
                  nb_enfants_sft nbi_points].freeze

    # Tarifs Navigo annuels Île-de-France Mobilités 2026 — référence unique quel que soit
    # le type de pass détenu (annuel/mois/semaine), fiche corrective codeur 17/08/2026,
    # fiche 3. À réviser chaque année (barème IDFM).
    # Exonération fiscale des heures sup/complémentaires : plafond annuel légal (art. 81 quater
    # CGI), 7 500 € net par an et par agent depuis 2022. Au-delà, la part excédentaire des heures
    # sup redevient imposable (base Q60) même si elle reste exonérée de cotisations sociales.
    # Un simulateur mensuel ne peut pas connaître ce cumul seul : @p[:cumul_hs_brut_anterieur]
    # (optionnel, 0 par défaut) permet à l'utilisateur de saisir le brut IT7/DHN/TP7/TP8 cumulé
    # de janvier au mois précédent (visible sur ses propres bulletins) pour obtenir une base Q60
    # exacte une fois le plafond approché ou dépassé.
    PLAFOND_ANNUEL_EXO_HS = BigDecimal("7500")

    WT1_ZONES_TABLE = {
      "1-5" => BigDecimal("998.80"),
      "2-3" => BigDecimal("976.80"),
      "3-4" => BigDecimal("950.40"),
      "4-5" => BigDecimal("928.40")
    }.freeze

    def self.call(params)
      new(params).call
    end

    def initialize(params)
      @p = params.with_indifferent_access
      @lines    = []
      @errors   = []
      @warnings = []
    end

    def call # rubocop:disable Metrics/MethodLength
      validate_required_params
      return failure_result if @errors.any?

      build_brut_lines
      compute_brut_total
      build_deduction_lines
      compute_totals

      Result.new(
        lines: @lines, brut_total: @brut_total, cotisations_total: @cotisations_total,
        net_social: @net_social, net_avant_pas: @net_avant_pas, net_paye: @net_paye,
        errors: @errors, warnings: @warnings
      )
    end

    private

    def validate_required_params
      REQUIRED.each { |key| @errors << "Paramètre manquant : #{key}" if @p[key].nil? }
    end

    # ---------------- BRUT ----------------

    def build_brut_lines # rubocop:disable Metrics/MethodLength
      add_tib
      add_cti
      add_prime_veil
      add_prime_iade
      add_indemnite_residence   # → @ir_montant, @ir_taux
      add_nbi
      add_ir_nbi                # → @ir_nbi_montant
      add_sft
      add_sft_nbi               # KS0 + KS1 (nécessite @ir_nbi_montant)
      add_iss                   # IS1 calculé automatiquement
      add_abattement_ppcr       # IBA (déduction PPCR, réduit le brut et l'assiette RAFP)
      add_dtc
      add_fmd
      add_jma
      add_dim_jf
      add_heures_sup_m2
      add_gardes_weekend
      add_psr
      add_lsu
      add_primes_diverses
      add_ft1
      add_ft9
      add_soins_critiques
    end

    def add_tib
      tib = tib_calculator.compute
      add_line(code: "BT0", label: "TR. MENS. REEL (TIB)", category: :fixe_calc, montant: tib,
               detail: "IM #{tib_calculator.indice_majore} × #{Iade::TibCalculator::VALEUR_POINT} × #{quotite_pct}")
    end

    def add_cti
      @cti_montant = Iade::AutoPrimesCalculator.cti(quotite)
      add_line(code: "CW1", label: "COMPL. TRAITEMENT (CTI/Ségur)", category: :auto,
               montant: @cti_montant,
               detail: "#{Iade::AutoPrimesCalculator::CTI_POINTS} pts × valeur_point × #{quotite_pct}")
    end

    # Prime infirmière (Ségur/Veil) : professions infirmières (IADE + IDE), pas AS.
    def add_prime_veil
      return unless @p[:profession].to_s.in?(%w[iade ide])

      add_line(code: "LP1", label: "PRIME INFIRMIERE (Veil)", category: :auto,
               montant: Iade::AutoPrimesCalculator.prime_veil(quotite),
               detail: "90,00 € × #{quotite_pct}")
    end

    # Prime spécifique infirmier anesthésiste : réservée aux IADE.
    def add_prime_iade
      return unless @p[:profession].to_s == "iade"

      add_line(code: "LPN", label: "PRIME SP INF ANEST (IADE)", category: :auto,
               montant: Iade::AutoPrimesCalculator.prime_iade(quotite), detail: "180,00 € × #{quotite_pct}")
    end

    def add_indemnite_residence
      ir = Iade::IrCalculator.new(tib: tib_montant, departement_code: @p[:departement_code]).compute
      @ir_montant = ir[:montant]
      @ir_zone    = ir[:zone]
      add_line(code: "BR0", label: "IND. DE RESIDENCE", category: :fixe_calc,
               montant: @ir_montant, detail: "Zone #{ir[:zone]} (#{ir[:taux_pct]}%)")
    end

    def add_nbi
      return if nbi_points.zero?

      montant = Iade::NbiCalculator.new(points: nbi_points).montant
      add_line(code: "KB1", label: "BONIFICATION IND. (NBI)", category: :fixe_calc,
               montant: montant, detail: "#{nbi_points} pts")
    end

    def add_ir_nbi
      return if nbi_points.zero?

      nbi_m = Iade::NbiCalculator.new(points: nbi_points).montant
      ir_nbi = Iade::IrCalculator.new(tib: nbi_m, departement_code: @p[:departement_code]).compute
      @ir_nbi_montant = ir_nbi[:montant]
      add_line(code: "KR0", label: "IND. RESID. N.B.I.", category: :fixe_calc,
               montant: @ir_nbi_montant, detail: "IR sur NBI")
    end

    def add_sft
      sft = Iade::SftCalculator.new(nb_enfants: nb_enfants, tib: tib_montant,
                                    garde_alternee: @p[:garde_alternee]).compute
      add_line(code: "CS0", label: "S.F.T. PERCU", category: :fixe_calc,
               montant: sft, detail: "#{nb_enfants} enfant(s)")
    end

    def add_sft_nbi # rubocop:disable Metrics/MethodLength
      return if nbi_points.zero? || nb_enfants.zero?

      nbi_m  = Iade::NbiCalculator.new(points: nbi_points).montant
      ir_nbi = @ir_nbi_montant || BigDecimal("0")
      taux   = sft_taux_nbi

      if taux.positive?
        ks0 = (nbi_m * taux).round(2)
        add_line(code: "KS0", label: "S.F.T. N.B.I.", category: :fixe_calc,
                 montant: ks0, detail: "#{(taux * 100).to_f.to_i}% × NBI")
      end

      ks1 = (BigDecimal("13") / BigDecimal("1900") * 12 * (nbi_m + ir_nbi)).round(2)
      add_line(code: "KS1", label: "ISS N.B.I.", category: :fixe_calc,
               montant: ks1, detail: "13/1900 × 12 × (NBI + IR_NBI)")
    end

    def add_iss
      override = @p[:iss_montant].to_f
      if override.positive?
        add_line(code: "IS1", label: "IND. SPEC.SUJETION (ISS)", category: :profile,
                 montant: BigDecimal(override.to_s), detail: "Saisie manuelle")
      else
        add_line(code: "IS1", label: "IND. SPEC.SUJETION (ISS)", category: :fixe_calc,
                 montant: iss_auto_montant, detail: "13/1900 × 12 × (TIB + IR)")
      end
    end

    def iss_auto_montant
      ir = @ir_montant || BigDecimal("0")
      (BigDecimal("13") / BigDecimal("1900") * 12 * (tib_montant + ir)).round(2)
    end

    def add_abattement_ppcr
      return if @p[:statut] == "contractuel"

      @iba_montant = (BigDecimal("389") * quotite / 12).round(2)
      add_line(code: "IBA", label: "ABAT.PPCR.CAT A", category: :auto,
               montant: -@iba_montant, detail: "389 € × #{quotite_pct} / 12")
    end

    def add_dtc
      return if @p[:dtc_montant].blank? || @p[:dtc_montant].to_f.zero?

      add_line(code: "DTC", label: "IND COMP CSG", category: :profile,
               montant: BigDecimal(@p[:dtc_montant].to_s), detail: "Profil bulletin")
    end

    # WT1 : remboursement de frais domicile-travail, hors rémunération brute, hors CSG/CRDS
    # et hors net social — ajouté après le net social, jamais dans @brut_lines_total
    # (fiche corrective codeur 17/08/2026, fiche 3).
    def add_wt1 # rubocop:disable Metrics/MethodLength
      return if @p[:wt1_a_abonnement].to_s == "non"

      montant = wt1_montant_net
      return unless montant

      total_absence = @p[:jours_carence].to_i + @p[:jours_cmo90].to_i + @p[:jours_cmo50].to_i
      return if total_absence > 60

      taux_label = wt1_nuit? ? "100% nuit" : "75% jour"
      detail = "#{taux_label} — hors brut, hors cotisations"
      if @p[:wt1_nuit_eligible].to_s == "nsp" && (variante = wt1_montant_net(force_nuit: true))
        detail += " — profil nuit non confirmé : variante 100% = #{variante.round(2)} €"
      end
      add_line(code: "WT1", label: "REMBOUR. TRANSPORT", category: :remboursement, type: :remboursement,
               montant: montant.round(2), detail: detail)
    end

    # XRN : participation agent au ticket restaurant des nuits éligibles (2,40 € / nuit,
    # M-1). Retenue nette distincte des cotisations sociales, appliquée après le net social
    # (fiche corrective codeur 17/08/2026). Ne pas confondre avec le self de jour, dispositif
    # séparé sans ligne de paie dans ce moteur.
    def add_xrn
      return unless @p[:xrn_eligible].to_s == "oui"

      nuits = @p[:xrn_nb_nuits].to_i
      return if nuits.zero?

      retenue = (nuits * BigDecimal("2.40")).round(2)
      add_line(code: "XRN", label: "RET. RESTAU. NUIT", category: :retenue_nette, type: :retenue_nette,
               montant: -retenue, detail: "#{nuits} nuit(s) éligible(s) × 2,40 €")
    end

    def add_fmd
      return unless @p[:simulate_fmd].to_s.in?(%w[1 true])

      jours = @p[:fmd_jours_annee].to_i
      return if jours < 30

      mois = @p[:mois_paie].to_s.split("-").last.to_i
      return unless mois.in?([10, 11])

      add_line(code: "FMD", label: "FORFAIT MOBILITES DUR.", category: :profile,
               montant: fmd_montant(jours), detail: "#{jours}j (#{@p[:fmd_mode]})")
    end

    # Heuristique WT1 (remboursement transport) uniquement — ne pas confondre avec la
    # période légale de nuit AP-HP (21h-6h) utilisée pour heures_nuit/hs_m2_nuit, qui
    # reste une saisie déclarative sans contrôle d'horaire dans ce moteur.
    def agent_nuit?
      debut = @p[:heure_debut_service].to_s.match(/(\d{2}:\d{2})/)&.[](1) || "07:36"
      debut >= "19:00"
    end

    # Question D (fiche 3) : profil nuit déclaré explicitement en priorité ; à défaut,
    # calcul prudent par défaut à 75% (heure de début de service, "07:36" jour par défaut).
    def wt1_nuit?
      case @p[:wt1_nuit_eligible].to_s
      when "oui" then true
      when "non" then false
      else agent_nuit?
      end
    end

    # tarif_annuel_ref = table_navigo_annee[zones] — référence unique quel que soit le type
    # de pass (annuel/mois/semaine) ; à défaut, montant annuel saisi manuellement (compat).
    def wt1_tarif_annuel_ref
      table_zone = WT1_ZONES_TABLE[@p[:wt1_zones].to_s]
      return table_zone if table_zone

      BigDecimal(@p[:navigo_montant_annuel].to_s) if @p[:navigo_montant_annuel].to_f.positive?
    end

    # Multiplie avant de diviser par 12 pour éviter la perte de précision d'une division
    # décimale répétée (998,80 / 12 × 75% arrondit à tort à 62,42 € au lieu de 62,43 €).
    def wt1_montant_net(force_nuit: false) # rubocop:disable Metrics/MethodLength, Metrics/PerceivedComplexity
      nuit = force_nuit || wt1_nuit?
      taux = nuit ? BigDecimal("1.00") : BigDecimal("0.75")
      result =
        if @p[:type_navigo] != "autre" && (tarif = wt1_tarif_annuel_ref)
          tarif * taux / 12
        elsif @p[:wt1_montant].to_f.positive?
          BigDecimal(@p[:wt1_montant].to_s) * taux
        end
      return unless result

      result /= 2 if quotite < BigDecimal("0.5")
      result
    end

    def fmd_montant(jours)
      if jours < 60 then BigDecimal("100")
      elsif jours < 100 then BigDecimal("200")
      else BigDecimal("300")
      end
    end

    def add_jma
      heures = @p[:heures_nuit].to_f
      return if heures.zero?

      montant = Iade::PlanningCalculator.indemnite_nuit(
        heures: heures, tib_mensuel: tib_montant, ir_mensuel: @ir_montant || 0
      )
      add_line(code: "JMA", label: "IND. NUIT MAJOREE", category: :var_m1,
               montant: montant, detail: "#{heures}h × 25% × base horaire (TIB+IR)", pay_lag: :mois_m1)
    end

    def add_dim_jf # rubocop:disable Metrics/MethodLength
      h_dim   = @p[:heures_dimanche].to_f
      h_ferie = @p[:heures_ferie].to_f
      h_regul = @p[:jw0_regul_heures].to_f
      return if h_dim.zero? && h_ferie.zero? && h_regul.zero?

      montant = Iade::PlanningCalculator.dimanche_ferie(heures_dim: h_dim + h_regul, heures_ferie: h_ferie)
      details = []
      details << "#{h_dim + h_ferie}h #{mois_en_clair(-1)}" if (h_dim + h_ferie).positive?
      details << "#{h_regul}h régularisation mois antérieurs" if h_regul.positive?
      add_line(code: "JW0", label: "IND. DIM. & JOURS FERIES", category: :var_m1,
               montant: montant, detail: "#{details.join(' + ')} × 7,50 €/h", pay_lag: :mois_m1)
      if (h_dim + h_ferie).positive?
        @warnings << "JW0 : vérifiez que vous avez saisi l'activité de #{mois_en_clair(-1)}"
      end
    end

    # Gardes, greffe/transplantation (TP7/TP8) : dispositifs propres à l'activité IADE
    # (bloc opératoire/réanimation). Ignorés pour IDE/AS même si des valeurs résiduelles
    # traînent dans les paramètres (ex. changement de profession en cours de saisie).
    def iade_only(value)
      @p[:profession].to_s == "iade" ? value.to_f : 0.0
    end

    def add_heures_sup_m2 # rubocop:disable Metrics/MethodLength
      nb = iade_only(@p[:nb_gardes])
      heures_equiv = @p[:heures_par_garde].presence&.to_f || 4.0

      result = Iade::HeuresSupM2Calculator.new(
        tib_mensuel: tib_montant,
        ir_mensuel: @ir_montant || 0,
        hs_m2_nuit: @p[:hs_m2_nuit].to_f,
        hs_m2_dimanche: @p[:hs_m2_dimanche].to_f,
        hs_m2_ferie: @p[:hs_m2_ferie].to_f,
        hs_m2_jour: @p[:hs_m2_jour].to_f,
        garde_heures: nb * heures_equiv,
        tp7_heures: iade_only(@p[:tp7_heures]),
        tp8_heures: iade_only(@p[:tp8_heures])
      ).compute
      return if result[:total].zero?

      result[:lines].each do |l|
        add_line(code: l[:code], label: l[:label], category: :var_m2, montant: l[:montant], detail: l[:detail],
                 pay_lag: :mois_m2)
      end
      @warnings << "Heures sup. : vérifiez que vous avez saisi l'activité de #{mois_en_clair(-2)}"
    end

    # Heures de garde faites le weekend : rémunérées directement au tarif HS nuit, hors
    # contingent (contrairement aux gardes de semaine, poolées avec les heures sup de nuit).
    def add_gardes_weekend
      heures = iade_only(@p[:heures_weekend_garde])
      return if heures.zero?

      taux = taux_hs_nuit
      montant = (heures * taux).round(2)
      add_line(code: "GAR", label: "GARDES WEEKEND (éq. HS nuit)", category: :var_m2,
               montant: BigDecimal(montant.to_s),
               detail: "#{heures}h × #{taux}€/h, hors contingent (M−2)", pay_lag: :mois_m2)
    end

    # Fiche 7 : en juin et décembre, PSR et LSU sont calculées automatiquement à partir de
    # l'échelon (et de son historique via date_entree_echelon) plutôt que saisies — un montant
    # saisi manuellement (Formulaire complet) reste prioritaire, pour compatibilité.
    def add_psr
      if @p[:montant_psr].to_f.positive?
        add_psr_line(montant_brut: BigDecimal(@p[:montant_psr].to_s), detail_base: "Montant saisi")
      elsif mois_psr_lsu?
        traitement_ref = semestre_traitements_base.first
        montant_brut = (traitement_ref * BigDecimal("0.075") * 6).round(2)
        add_psr_line(montant_brut: montant_brut, detail_base: "7,5% × #{traitement_ref.round(2)}€ × 6")
      end
    end

    def add_psr_line(montant_brut:, detail_base:)
      jours = @p[:jours_absence_psr].to_i
      perte = jours.positive? ? (montant_brut * jours / BigDecimal("70")).round(2) : BigDecimal("0")
      montant = [montant_brut - perte, BigDecimal("0")].max
      detail = jours.positive? ? "#{detail_base} − abatt. #{jours}j/70 (−#{perte}€)" : detail_base
      # En décembre, un écart résiduel non expliqué subsiste sur bulletin réel (fiche 7) : le
      # montant reste une estimation.
      label = mois_decembre? ? "PRIME DE SERVICE (estimation)" : "PRIME DE SERVICE"
      add_line(code: "PSR", label: label, category: :prime_variable, montant: montant.round(2), detail: detail)
    end

    def add_lsu
      if @p[:montant_lsu].to_f.positive?
        add_line(code: "LSU", label: "INDEM. EXCEP.", category: :prime_variable,
                 montant: BigDecimal(@p[:montant_lsu].to_s), detail: "Montant saisi")
      elsif mois_psr_lsu?
        total = semestre_traitements_base.sum
        montant = (total * BigDecimal("0.03025")).round(2)
        add_line(code: "LSU", label: "INDEM. EXCEP. (LSU)", category: :prime_variable,
                 montant: montant, detail: "3,025% × total des traitements du semestre (#{total.round(2)}€)")
      end
    end

    def mois_psr_lsu?
      @p[:mois_paie].to_s.split("-").last.in?(%w[06 12])
    end

    def mois_decembre?
      @p[:mois_paie].to_s.split("-").last == "12"
    end

    # Traitement de base (TIB seul, hors résidence) des 6 mois du semestre calendaire
    # (janvier-juin pour une paie de juin, juillet-décembre pour une paie de décembre),
    # en tenant compte d'un éventuel changement d'échelon en cours de semestre
    # (date_entree_echelon) — fiche 7.
    def semestre_traitements_base
      @semestre_traitements_base ||= begin
        annee, mois = @p[:mois_paie].to_s.split("-").map(&:to_i)
        premier_mois = mois == 6 ? 1 : 7
        (0..5).map do |offset|
          date = Date.new(annee, premier_mois + offset, 1)
          echelon = echelon_au(date)
          Iade::TibCalculator.new(grade: @p[:grade], echelon: echelon, quotite: quotite, date_effet: date).compute
        end
      end
    end

    # Échelon en vigueur à une date donnée : avant date_entree_echelon, l'échelon précédent ;
    # à partir de cette date (incluse), l'échelon actuel. Sans date renseignée, l'échelon actuel
    # pour les 6 mois (fiche 7 : "Sans date : 6 fois le traitement actuel").
    def echelon_au(date)
      echelon_actuel = @p[:echelon].to_i
      return echelon_actuel if @p[:date_entree_echelon].blank?

      date_entree = @p[:date_entree_echelon].is_a?(Date) ? @p[:date_entree_echelon] : Date.parse(@p[:date_entree_echelon].to_s)
      return echelon_actuel if date >= date_entree

      [echelon_actuel - 1, 1].max
    rescue ArgumentError, TypeError
      echelon_actuel
    end

    def add_primes_diverses
      montant = @p[:montant_primes_diverses].to_f
      return if montant.zero?

      add_line(code: "DIV", label: "PRIMES DIVERSES", category: :prime_variable,
               montant: BigDecimal(montant.to_s), detail: "Montant saisi")
    end

    # FT1 : indemnité de tutorat de stagiaire (54 €/semaine), soumise CSG/CRDS + RAFP plafonnée,
    # hors assiette CNRACL, hors exonération HS (Règle donnée au codeur, cahier §FT1).
    def add_ft1
      mode = @p[:ft1_mode].presence || "semaines"
      montant, detail = if mode == "montant"
                          [@p[:ft1_montant].to_f, "Montant saisi"]
                        else
                          semaines = @p[:ft1_semaines].to_i
                          [semaines * 54.0, "#{semaines} semaine(s) × 54 €"]
                        end
      return if montant.zero?

      add_line(code: "FT1", label: "IND. TUTORAT STAGIAIRE", category: :prime_variable,
               montant: BigDecimal(montant.to_s).round(2), detail: detail)
    end

    # FT9 : prime tutorat soignant, 190 €/mois fixe, mêmes règles de cotisation que FT1.
    # Non automatique : seuls les agents désignés tuteurs la perçoivent.
    def add_ft9
      return unless @p[:ft9_actif].to_s.in?(%w[1 true])

      montant = @p[:ft9_montant].presence&.to_f || 190.0
      add_line(code: "FT9", label: "PRIME TUTORAT SOIGNANT", category: :prime_variable,
               montant: BigDecimal(montant.to_s), detail: "Prime mensuelle fixe")
    end

    # Prime de soins critiques (réanimation/soins intensifs), 118 €/mois fixe (fiche 6).
    def add_soins_critiques
      return unless @p[:soins_critiques].to_s.in?(%w[1 true])

      add_line(code: "SCR", label: "PRIME SOINS CRITIQUES", category: :prime_variable,
               montant: BigDecimal("118"), detail: "Prime mensuelle fixe")
    end

    # Les retenues d'absence réduisent le brut (comme sur le bulletin imprimé) — elles ne
    # sont PAS des cotisations salariales, donc `type: :absence`, pas `:deduction` (voir
    # compute_totals et absence_retenues_total).
    def add_retenues_absence
      return unless absence_jours?

      calc = Iade::AbsencesCalculator.new(**absence_calc_args)
      calc.retenues.each do |r|
        add_line(code: r[:code], label: r[:label], category: :absence, montant: r[:montant],
                 detail: r[:detail], type: :absence)
      end
    end

    def absence_retenues_total
      @lines.select { |l| l[:type] == :absence }.sum { |l| l[:montant] }
    end

    def absence_jours?
      @p[:jours_carence].to_i.positive? ||
        @p[:jours_cmo90].to_i.positive? ||
        @p[:jours_cmo50].to_i.positive? ||
        @p[:jours_clm_cld_plein].to_i.positive? ||
        @p[:jours_clm_cld_demi].to_i.positive? ||
        @p[:jours_anr].to_i.positive?
    end

    def absence_calc_args
      { params: @p,
        tib: line_montant("BT0"), cti: line_montant("CW1"),
        ir: line_montant("BR0"), nbi: line_montant("KB1"),
        ir_nbi: line_montant("KR0"), ks1: line_montant("KS1"),
        iss: line_montant("IS1"), veil: line_montant("LP1"),
        iade: line_montant("LPN"), dtc: line_montant("DTC"), iba: line_montant("IBA"),
        brut_total: @brut_lines_total, jours_calendaires: jours_calendaires_du_mois }
    end

    def jours_calendaires_du_mois
      Date.strptime(@p[:mois_paie].to_s, "%Y-%m").end_of_month.day
    rescue ArgumentError, TypeError
      30
    end

    # ---------------- DÉDUCTIONS ----------------

    def add_retraite_principale
      case @p[:statut]
      when "contractuel"
        add_retraite_ircantec
      else
        add_retraite_cnracl
      end
    end

    def add_retraite_cnracl # rubocop:disable Metrics/MethodLength
      assiette_cnracl = tib_montant + (@cti_montant || Iade::AutoPrimesCalculator.cti(quotite))
      assiette_cnracl -= line_montant("30A")

      add_deduction(code: "RCN", label: "CNRACL RETRAITE",
                    montant: Iade::CotisationsCalculator.cnracl(assiette: assiette_cnracl),
                    detail: "11,10% × (TIB + CTI − retenue carence)")

      if nbi_points.positive?
        nbi_m = Iade::NbiCalculator.new(points: nbi_points).montant
        add_deduction(code: "RCB", label: "CNRACL – N.B.I.",
                      montant: Iade::CotisationsCalculator.cnracl(assiette: nbi_m), detail: "11,10% × NBI")
      end

      rafp = Iade::CotisationsCalculator.rafp(
        assiette_primes: brut_primes_total,
        tib_annuel: tib_montant * 12
      )
      add_deduction(code: "RAF", label: "RETRAITE ADD.TITU. (RAFP)",
                    montant: rafp, detail: "5% plafonné à 20% du TIB annuel")
    end

    def add_retraite_ircantec
      assiette = tib_montant + (@cti_montant || Iade::AutoPrimesCalculator.cti(quotite)) + brut_primes_total
      add_deduction(code: "RET", label: "RETRAITE IRCANTEC",
                    montant: Iade::CotisationsCalculator.ircantec(assiette: assiette),
                    detail: "4,01% tranche A (contractuel)")
    end

    # UC8 et Q60/PAS sont volontairement exclus d'ici : ce sont des éléments du bloc fiscal
    # (cf. add_impot_revenu), pas des cotisations salariales — UC8 en particulier n'est
    # jamais une retenue réelle sur le net avant PAS (fiche corrective codeur 17/08/2026).
    def build_deduction_lines
      add_retenues_absence
      add_retraite_principale

      base_csg = Iade::CotisationsCalculator.base_csg(montant: @brut_lines_total - absence_retenues_total)

      @ucb_montant = Iade::CotisationsCalculator.csg_crds(base_csg: base_csg)
      add_deduction(code: "UCB", label: "C.S.G. ET R.D.S.", montant: @ucb_montant, detail: "2,90%")

      add_deduction(code: "UCX", label: "CSG MALADIE TITUL.",
                    montant: Iade::CotisationsCalculator.csg_maladie(base_csg: base_csg), detail: "6,80%")

      # VR7 (réduction cotis. retraite sur HS, régime L241-17 CSS) est gouverné par le brut HS
      # du mois sans plafond annuel — mécanisme distinct de l'exonération fiscale de Q60/UC8.
      # UC8 lui-même est fiscal : son assiette suit le même plafond annuel que Q60 (même pool).
      # Fiche 11 : la réduction vaut 5% du plus petit des deux montants — les heures sup payées
      # ce mois-ci, ou 20% du traitement de base — et n'est PAS égale au RAFP (coïncidence
      # fréquente chez les IADE quand les heures sup dépassent ce plafond, fausse pour les autres).
      if hs_montant_total.positive?
        @uc8_montant = Iade::CotisationsCalculator.csg_hs(assiette_hs: hs_exonerees_effectif)
        plafond_vr7 = tib_montant * BigDecimal("0.20")
        assiette_vr7 = [hs_montant_total, plafond_vr7].min
        vr7 = (assiette_vr7 * BigDecimal("0.05")).round(2)
        add_deduction(code: "VR7", label: "REDUC COTIS SUR HS",
                      montant: -vr7, detail: "5% × min(HS payées, 20% × traitement de base)")
      else
        @uc8_montant = BigDecimal("0")
      end
    end

    # Bloc fiscal : calculé APRÈS le net avant PAS, ne le modifie jamais. Base Q60 = net
    # social + UCB + UC8 - part des heures sup effectivement exonérées ce mois (plafonnée
    # par le reliquat annuel restant, voir PLAFOND_ANNUEL_EXO_HS).
    def add_impot_revenu
      return if @p[:taux_pas].blank?

      hs_exo   = hs_exonerees_effectif
      base_q60 = @net_social + @ucb_montant + @uc8_montant - hs_exo
      taux     = BigDecimal(@p[:taux_pas].to_s) / 100
      pas      = Iade::CotisationsCalculator.pas(base_imposable: base_q60, taux: taux)

      @lines << { code: "Q60", label: "MT PAS TAUX PERS", category: :fiscal, montant: pas.round(2),
                  detail: "Base #{base_q60.round(2)} € × #{@p[:taux_pas]}%", type: :fiscal,
                  base_imposable: base_q60.round(2), taux_pas: @p[:taux_pas],
                  estimatif: hs_exonerees_brut_total.positive? }
      @pas_montant = pas

      if hs_exo < hs_exonerees_brut_total
        @warnings << "Plafond annuel d'exonération fiscale des heures sup (7 500 €) atteint : " \
                     "#{(hs_exonerees_brut_total - hs_exo).round(2)} € de vos heures sup de ce mois redeviennent imposables."
      end
    end

    # IT5/IT7/DHN/IT8/TP7/TP8/GAR : famille complète des heures sup/gardes bénéficiant de
    # l'exonération fiscale (Complément simulateur PAS §1 — codes exacts observés sur bulletin).
    def hs_exonerees_brut_total
      codes = %w[IT5 IT7 DHN IT8 TP7 TP8 GAR]
      @lines.select { |l| l[:type] == :brut && codes.include?(l[:code]) }.sum { |l| l[:montant] }
    end

    # cumul_hs_brut_anterieur = somme des lignes IT5/IT7/DHN/IT8/TP7/TP8/GAR (brut, avant
    # exonération) des bulletins de janvier au mois précédent — équivalent au cumul déjà
    # exonéré tant que le plafond n'est pas dépassé, et plafonné de la même façon une fois
    # qu'il l'est ; c'est la seule des deux formulations qu'un agent peut reconstituer
    # directement depuis ses bulletins (le cumul "déjà exonéré" lui-même n'apparaît nulle
    # part sur un bulletin AP-HP).
    def hs_exonerees_effectif
      cumul_anterieur = BigDecimal(@p[:cumul_hs_brut_anterieur].to_s.presence || "0")
      reliquat = [PLAFOND_ANNUEL_EXO_HS - cumul_anterieur, BigDecimal("0")].max
      [hs_exonerees_brut_total, reliquat].min
    end

    # ---------------- TOTAUX ----------------

    def compute_brut_total
      @brut_lines_total = @lines.select { |l| l[:type] == :brut }.sum { |l| l[:montant] }
    end

    # Chaîne fiche corrective codeur 17/08/2026 :
    # BRUT - cotisations = NET SOCIAL ; NET SOCIAL + WT1 - XRN = NET AVANT PAS.
    # WT1/XRN n'entrent ni dans le brut, ni dans les cotisations, ni dans l'assiette Q60.
    # Le brut imprimé sur le bulletin est net des retenues d'absence (elles ne sont pas des
    # cotisations) — cf. add_retenues_absence / absence_retenues_total.
    def compute_totals
      deduct_lines = @lines.select { |l| l[:type] == :deduction }

      @brut_total        = @brut_lines_total - absence_retenues_total
      @cotisations_total = deduct_lines.sum { |l| l[:montant] }
      @net_social        = @brut_total - @cotisations_total

      add_wt1
      add_xrn
      @net_avant_pas = @net_social + line_montant("WT1") + line_montant("XRN")

      @pas_montant = BigDecimal("0")
      add_impot_revenu

      mutuelle  = BigDecimal(@p[:mutuelle].to_s.presence || "0")
      @net_paye = @net_avant_pas - @pas_montant - mutuelle
    end

    # ---------------- HELPERS ----------------

    def add_line(code:, label:, category:, montant:, detail: nil, pay_lag: nil, type: :brut) # rubocop:disable Metrics/ParameterLists
      @lines << { code: code, label: label, category: category, montant: montant.to_d.round(2),
                  detail: detail, pay_lag: pay_lag, type: type }
    end

    def add_deduction(code:, label:, montant:, detail: nil)
      @lines << { code: code, label: label, category: :deduction, montant: montant.to_d.round(2),
                  detail: detail, type: :deduction }
    end

    def line_montant(code)
      @lines.find { |l| l[:code] == code }&.dig(:montant) || BigDecimal("0")
    end

    def mois_en_clair(decalage = 0)
      Iade::MoisEnClair.call(@p[:mois_paie], decalage: decalage)
    end

    def tib_calculator
      @tib_calculator ||= Iade::TibCalculator.new(grade: @p[:grade], echelon: @p[:echelon].to_i, quotite: quotite)
    end

    def tib_montant
      @tib_montant ||= tib_calculator.compute
    end

    def quotite
      @quotite ||= BigDecimal(@p[:quotite].to_s)
    end

    def quotite_pct
      "#{(quotite * 100).to_i}%"
    end

    # Tout IADE titulaire a d'office 15 points de NBI (décret n° 2017-1527) — fiche 15 : la
    # question n'est plus posée dans ce cas, la valeur saisie (le cas échéant) est ignorée.
    def nbi_points
      @nbi_points ||= if @p[:profession].to_s == "iade" && @p[:statut].to_s == "titulaire"
                        15
                      else
                        @p[:nbi_points].to_i
                      end
    end

    def nb_enfants
      @nb_enfants ||= @p[:nb_enfants_sft].to_i
    end

    def sft_taux_nbi
      case nb_enfants
      when 0, 1 then BigDecimal("0")
      when 2    then BigDecimal("0.03")
      when 3    then BigDecimal("0.08")
      else           BigDecimal("0.08") + ((nb_enfants - 3) * BigDecimal("0.06"))
      end
    end

    def brut_primes_total
      # IBA (négatif) réduit l'assiette RAFP ; PSR/LSU soumis RAFP selon plafond (PDF §8)
      codes = %w[CW1 LP1 LPN IS1 JMA JW0 IT5 IT7 DHN IT8 TP7 TP8 IBA PSR LSU DIV FT1 FT9 SCR]
      total = @lines.select { |l| codes.include?(l[:code]) && l[:type] == :brut }.sum { |l| l[:montant] }
      [total, BigDecimal("0")].max
    end

    # Assiette du régime de réduction de cotisations retraite sur HS (VR7, L241-17 CSS) :
    # GAR/IT5/IT7/DHN/IT8 = heures sup et gardes-équivalent — TP7/TP8 (greffe/transplantation)
    # en sont exclus, régime distinct, même s'ils entrent dans l'exonération fiscale (Q60/UC8).
    def hs_montant_total
      @lines.select { |l| l[:type] == :brut && %w[GAR IT5 IT7 DHN IT8].include?(l[:code]) }
            .sum { |l| l[:montant] }
    end

    def taux_hs_nuit
      Iade::PlanningCalculator.taux_hs(:nuit, tib_mensuel: tib_montant, ir_mensuel: @ir_montant || BigDecimal("0"))
    end

    def failure_result
      Result.new(lines: [], brut_total: BigDecimal("0"), cotisations_total: BigDecimal("0"),
                 net_social: BigDecimal("0"), net_avant_pas: BigDecimal("0"),
                 net_paye: BigDecimal("0"), errors: @errors, warnings: [])
    end
  end
end
