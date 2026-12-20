class SimulationsController < ApplicationController
  before_action :authenticate_user!
  before_action :set_simulation, only: %i[show compare upload_bulletin estimer_impot]

  IR_ZONES = { "75" => 1, "92" => 1, "93" => 1, "94" => 1,
               "77" => 2, "78" => 2, "91" => 2, "95" => 2 }.freeze
  IR_TAUX  = { 1 => 0.03, 2 => 0.01, 3 => 0.00 }.freeze

  def index
    @simulations = current_user.simulation_sessions.recent.limit(20)
  end

  def new
    defaults = current_user.simulation_defaults
    @simulation = SimulationSession.new(defaults.merge(
                                          mois_paie: Date.today.strftime("%Y-%m")
                                        ))
    @current_step = 0
    @profile_completed = current_user.profile_completed?
    # Fiche 9 : pas de valeurs par défaut trompeuses avant que le grade/échelon soient
    # réellement connus (profil enregistré) — un nouvel agent voit des tirets jusqu'à ce
    # qu'il réponde lui-même, le panneau live (updateSidebar) prend ensuite le relais.
    if @profile_completed
      @tib_preview = compute_tib_preview(@simulation)
      @carriere    = compute_carriere_preview(@simulation)
    end
    @agent_profil = current_user.attributes.symbolize_keys.slice(*User::PROFILE_FIELDS)
  end

  def create
    @simulation = current_user.simulation_sessions.new(simulation_params)

    if @simulation.save
      result = @simulation.simulate!

      if result.errors.any?
        flash.now[:alert] = result.errors.join(", ")
        @current_step = 0
        @tib_preview = compute_tib_preview(@simulation)
        @carriere    = compute_carriere_preview(@simulation)
        render :new, status: :unprocessable_entity
      else
        @simulation.update!(
          result_brut_total: result.brut_total,
          result_cotisations_total: result.cotisations_total,
          result_net_avant_pas: result.net_avant_pas,
          result_net_paye: result.net_paye,
          result_lines: result.lines.map { |l| l.transform_values(&:to_s) }
        )
        current_user.update_profile_from_simulation!(@simulation, agent_profil_params)

        if apply_real_bulletin_data!(@simulation)
          redirect_to compare_simulation_path(@simulation),
                      notice: "Simulation calculée avec succès. Comparaison avec votre bulletin ci-dessous."
        else
          redirect_to simulation_path(@simulation), notice: "Simulation calculée avec succès."
        end
      end
    else
      @current_step = 0
      @tib_preview = compute_tib_preview(@simulation)
      @carriere    = compute_carriere_preview(@simulation)
      flash.now[:alert] = @simulation.errors.full_messages.join(" · ")
      render :new, status: :unprocessable_entity
    end
  end

  def show
    @result       = @simulation.simulate!
    @carriere     = Iade::CarriereCalculator.new(
      grade: @simulation.grade,
      echelon: @simulation.echelon,
      quotite: @simulation.quotite,
      ir_taux: ir_taux_for(@simulation),
      date_entree_echelon: @simulation.date_entree_echelon
    ).compute
    @self_de_jour = compute_self_de_jour(@simulation)
    @xrn_info     = compute_xrn_info(@simulation)
  end

  def compare
    @result = @simulation.simulate!

    if request.post?
      apply_real_bulletin_data!(@simulation)
      redirect_to compare_simulation_path(@simulation) + "#comparison-result"
      return
    end

    return unless @simulation.real_brut_total.present? || @simulation.real_lines.present?

    @comparison = Iade::PayslipComparison.compare(
      simulated_result: @result,
      real_lines: @simulation.real_lines || {},
      real_totals: {
        brut: @simulation.real_brut_total,
        net: @simulation.real_net_paye
      }
    )
  end

  def upload_bulletin
    if params[:bulletin].present?
      @simulation.bulletin_pdf.attach(params[:bulletin])
      # Télécharger vers un fichier temporaire avec la bonne extension
      content_type = @simulation.bulletin_pdf.content_type
      extension = case content_type
                  when "application/pdf"  then ".pdf"
                  when "image/jpeg"       then ".jpg"
                  when "image/png"        then ".png"
                  when "image/heic"       then ".heic"
                  else ".pdf" # rubocop:disable Lint/DuplicateBranch
                  end

      tmp = Tempfile.new(["bulletin", extension])
      tmp.binmode
      @simulation.bulletin_pdf.download { |chunk| tmp.write(chunk) }
      tmp.flush

      result = Iade::Ocr::BulletinExtractor.call(file_path: tmp.path)
      tmp.close
      tmp.unlink

      if result.errors.any?
        redirect_to compare_simulation_path(@simulation),
                    alert: "Extraction échouée : #{result.errors.join(', ')}"
        return
      end

      @simulation.update!(
        real_lines: result.lines.transform_values(&:to_s).presence || {},
        real_brut_total: result.totals[:brut],
        real_net_paye: result.totals[:net_paye]
      )

      redirect_to compare_simulation_path(@simulation),
                  notice: "Bulletin extrait avec succès (#{result.lines.size} lignes trouvées, confiance : #{result.confidence})."
    else
      redirect_to compare_simulation_path(@simulation), alert: "Aucun fichier sélectionné."
    end
  end

  # "Estimer aussi mon impôt" en page résultat (fiche 8) : le mode guidé ne pose plus les
  # questions taux_pas/cumul_hs_brut_anterieur pendant la simulation — l'agent peut les
  # renseigner après coup, ici, sans recommencer la simulation. `show` recalcule déjà
  # systématiquement @result depuis les attributs courants de @simulation (simulate!),
  # donc persister ces deux champs suffit à faire apparaître la ligne Q60/PAS au prochain
  # rendu, sans dupliquer la logique de calcul.
  def estimer_impot
    @simulation.update!(estimer_impot_params)
    current_user.update_profile_from_simulation!(@simulation) # "Garder ce taux dans le profil"
    redirect_to simulation_path(@simulation), notice: "Estimation d'impôt mise à jour."
  end

  # Extraction OCR à la volée depuis "Nouvelle simulation", avant qu'une simulation existe
  # (donc sans token, pas d'ActiveStorage attach ici — le fichier est réattaché normalement
  # au submit final du wizard via simulation_params). Ne persiste jamais rien.
  def extract_bulletin # rubocop:disable Metrics/MethodLength
    file = params[:bulletin]
    unless file.present?
      render json: { errors: ["Aucun fichier reçu."] }, status: :unprocessable_entity
      return
    end

    extension = case file.content_type
                when "application/pdf" then ".pdf"
                when "image/jpeg"      then ".jpg"
                when "image/png"       then ".png"
                when "image/heic"      then ".heic"
                else ".pdf" # rubocop:disable Lint/DuplicateBranch
                end

    tmp = Tempfile.new(["bulletin_extract", extension])
    tmp.binmode
    tmp.write(file.read)
    tmp.flush

    result = Iade::Ocr::BulletinExtractor.call(file_path: tmp.path)

    render json: {
      header: result.header || {},
      real_lines: result.lines.transform_values(&:to_s),
      real_totals: { brut: result.totals[:brut], net: result.totals[:net_paye] },
      confidence: result.confidence,
      warnings: result.warnings,
      errors: result.errors
    }
  ensure
    tmp&.close
    tmp&.unlink
  end

  # Panneau live (wizard "Nouvelle simulation") : même moteur de calcul que #show/#create,
  # appelé à chaque modification du formulaire (debounced côté JS) pour éviter toute
  # divergence entre l'aperçu et le résultat final (fiche corrective codeur, lot 1).
  # Ne persiste jamais rien — `valid?` sert uniquement à déclencher le callback
  # `compute_absence_totals` sur un enregistrement non sauvegardé.
  def preview
    simulation = SimulationSession.new(simulation_params)
    simulation.valid?
    result = simulation.simulate!

    render json: {
      lines: result.lines.map { |l| l.transform_values { |v| v.is_a?(BigDecimal) ? v.to_f : v } },
      brut_total: result.brut_total.to_f,
      cotisations_total: result.cotisations_total.to_f,
      net_social: result.net_social.to_f,
      net_avant_pas: result.net_avant_pas.to_f,
      net_paye: result.net_paye.to_f,
      errors: result.errors
    }
  end

  def tib_preview
    grade   = params[:grade] || "grade1"
    echelon = params[:echelon].to_i
    quotite = params[:quotite]&.to_d || BigDecimal("1.0")

    calc = Iade::TibCalculator.new(grade: grade, echelon: echelon, quotite: quotite)
    tib  = calc.compute

    render json: {
      indice_majore: calc.indice_majore,
      tib: tib.to_f.round(2),
      taux_horaire: calc.taux_horaire.to_f.round(4)
    }
  rescue ArgumentError => e
    render json: { error: e.message }, status: :unprocessable_entity
  end

  private

  # Persiste les données "réelles" (bulletin) issues des params `real_lines`/`real[brut]`/
  # `real[net]` — mêmes clés que le formulaire manuel de #compare et que l'upload différé
  # (#upload_bulletin). Écrit toujours (y compris pour effacer si soumis vide, comportement
  # historique de #compare) ; retourne un booléen indiquant si des données étaient présentes,
  # utilisé par #create pour décider de rediriger vers la comparaison.
  def apply_real_bulletin_data!(sim)
    real_lines = params[:real_lines]&.to_unsafe_h&.compact_blank
    has_data   = real_lines.present? || params.dig(:real, :brut).present? || params.dig(:real, :net).present?

    sim.update!(
      real_lines: real_lines,
      real_brut_total: params.dig(:real, :brut).presence,
      real_net_paye: params.dig(:real, :net).presence
    )

    has_data
  end

  def set_simulation
    @simulation = current_user.simulation_sessions.find_by!(token: params[:token])
  rescue ActiveRecord::RecordNotFound
    redirect_to simulations_path, alert: "Simulation introuvable."
  end

  def ir_taux_for(sim)
    zone = IR_ZONES[sim.departement_code.to_s] || 3
    IR_TAUX[zone]
  end

  def compute_tib_preview(sim)
    calc = Iade::TibCalculator.new(grade: sim.grade, echelon: sim.echelon, quotite: sim.quotite || 1.0)
    tib  = calc.compute
    { indice_majore: calc.indice_majore, tib: tib, taux_horaire: calc.taux_horaire }
  rescue StandardError
    nil
  end

  # Coût informatif du self de jour — jamais soustrait de la paie simulée (fiche
  # corrective codeur 17/08/2026, fiche 2).
  def compute_self_de_jour(sim)
    return nil unless sim.self_repas_eligible == "oui"

    nb_repas = sim.self_nb_repas.to_i
    return nil if nb_repas.zero?

    tib = compute_tib_preview(sim)
    return nil unless tib

    Iade::SelfDeJourCalculator.call(
      nb_repas: nb_repas, indice_majore: tib[:indice_majore], mois_paie: sim.mois_paie
    )
  rescue StandardError
    nil
  end

  # Valeur du ticket restaurant et participation employeur — hors salaire, purement
  # informatif (fiche corrective codeur 17/08/2026, fiche 1, "Calcul moteur").
  def compute_xrn_info(sim)
    return nil unless sim.xrn_eligible == "oui"

    nuits = sim.xrn_nb_nuits.to_i
    return nil if nuits.zero?

    {
      nuits: nuits,
      ticket_valeur: (nuits * BigDecimal("6.00")).round(2),
      participation_employeur: (nuits * BigDecimal("3.60")).round(2),
      retenue: (nuits * BigDecimal("2.40")).round(2)
    }
  end

  def compute_carriere_preview(sim)
    Iade::CarriereCalculator.new(
      grade: sim.grade,
      echelon: sim.echelon,
      quotite: sim.quotite || 1.0,
      ir_taux: ir_taux_for(sim),
      date_entree_echelon: sim.date_entree_echelon
    ).compute
  rescue StandardError
    nil
  end

  # Champs du profil agent qui ne sont PAS des colonnes de simulation_sessions (horaires de
  # soir/nuit, fiche 19) : soumis séparément via des champs cachés `user[...]` du formulaire,
  # recopiés dans le profil par #create (fiche 1 point 3).
  def agent_profil_params
    return {} unless params[:user]

    params.require(:user).permit(:horaire_soir_debut, :horaire_soir_fin,
                                  :horaire_nuit_debut, :horaire_nuit_fin,
                                  :encadre_etudiants).to_h
  end

  def estimer_impot_params
    params.require(:simulation_session).permit(:taux_pas, :cumul_hs_brut_anterieur)
  end

  def simulation_params
    params.require(:simulation_session).permit(
      :mois_paie, :profession, :statut, :grade, :echelon, :quotite, :type_cycle,
      :departement_code,
      :nb_enfants_sft, :garde_alternee,
      :nbi_points, :iss_montant, :dtc_montant, :wt1_montant,
      :taux_pas, :mutuelle,
      :heures_nuit,
      :xrn_eligible, :xrn_nb_nuits,
      :self_repas_eligible, :self_nb_repas,
      :heures_dimanche, :heures_ferie, :jw0_regul_heures,
      :hs_m2_nuit, :hs_m2_dimanche, :hs_m2_ferie, :hs_m2_jour, :cumul_hs_brut_anterieur,
      :tp7_heures, :tp8_heures,
      :montant_psr, :jours_absence_psr, :montant_lsu,
      :montant_primes_diverses,
      :ft1_mode, :ft1_montant, :ft1_semaines,
      :ft9_actif, :ft9_montant,
      :nb_gardes, :heures_par_garde, :heures_weekend_garde,
      :date_entree_echelon,
      :heure_debut_service, :heure_fin_service,
      :nb_matins, :nb_apres_midi, :nb_soirs, :nb_nuits,
      :soins_critiques,
      :type_navigo, :navigo_montant_annuel,
      :wt1_a_abonnement, :wt1_zones, :wt1_nuit_eligible,
      :simulate_fmd, :fmd_mode, :fmd_jours_annee,
      :confirm_decalage, :bulletin_pdf, :nsp_fields,
      absences: %i[type date_debut date_fin continuation compteur_90j_depasse imputabilite_service palier]
    )
  end
end
