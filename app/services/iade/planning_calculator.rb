# frozen_string_literal: true

module Iade
  module PlanningCalculator
    HEURES_ANNUELLES_FPH = BigDecimal("1820")
    TAUX_HORAIRE_IDJF    = BigDecimal("7.50")

    # Taux IHTS FPH (Décret heures supplémentaires) — base = (TIB + IR) × 12 / 1820
    TAUX_JOUR = BigDecimal("1.26")
    TAUX_DHN  = BigDecimal("0.25")

    PAS_TRONCATURE_TAUX = BigDecimal("0.01")

    # Troncature (coupe, n'arrondit jamais) au centime — règle moteur AP-HP vérifiée sur
    # bulletins (fiche 12) : chaque étape du calcul est coupée à 2 décimales avant de servir de
    # base à la suivante (ex. IADE grade 2 éch. 4 : base 21,6637 € → 21,66 €, jour 27,2916 € →
    # 27,29 €, nuit 54,58 €, jamais 54,59 €/54,580 €).
    def self.tronquer_taux(taux)
      (BigDecimal(taux.to_s) / PAS_TRONCATURE_TAUX).floor * PAS_TRONCATURE_TAUX
    end

    # Base horaire FPH = (TIB + IR) × 12 / 1820. Non coupée ici : la JMA (indemnite_nuit) utilise
    # cette valeur en pleine précision (ex. 16,4149 €, fiche 19) ; seul le calcul des heures sup
    # (taux_hs, fiche 12) coupe à 2 décimales, dès cette première étape.
    def self.base_horaire(tib_mensuel:, ir_mensuel: 0)
      (BigDecimal(tib_mensuel.to_s) + BigDecimal(ir_mensuel.to_s)) * 12 / HEURES_ANNUELLES_FPH
    end

    # Taux horaire IHTS pour une catégorie (:jour, :nuit, :dim_jf, :dhn), en 4 étapes (fiche 12) :
    # base horaire coupée, puis heure de jour = base × 1,26 coupée, dont dérivent nuit (× 2,
    # exact) et dimanche/férié (× 5/3, coupé) — jamais de calcul indépendant depuis la base brute,
    # pour que les deux affichages (carte carrière et ligne de résultat) retombent toujours sur
    # la même valeur (fiche 14).
    def self.taux_hs(categorie, tib_mensuel:, ir_mensuel: 0)
      base = tronquer_taux(base_horaire(tib_mensuel: tib_mensuel, ir_mensuel: ir_mensuel))
      return tronquer_taux(base * TAUX_DHN) if categorie == :dhn

      jour = tronquer_taux(base * TAUX_JOUR)
      case categorie
      when :jour   then jour
      when :nuit   then tronquer_taux(jour * 2)
      when :dim_jf then tronquer_taux(jour * 5 / BigDecimal("3"))
      else raise ArgumentError, "Catégorie d'heure sup inconnue : #{categorie}"
      end
    end

    # JMA (travail de nuit) = 25 % × base_horaire × heures
    def self.indemnite_nuit(heures:, tib_mensuel:, ir_mensuel: 0)
      return BigDecimal("0") if heures.to_f.zero?

      taux = base_horaire(tib_mensuel: tib_mensuel, ir_mensuel: ir_mensuel) * BigDecimal("0.25")
      (taux * BigDecimal(heures.to_s)).round(2)
    end

    # IDJF (dimanche / JF non-HS) = 7,50 €/h fixe (60 € / 8 h) — indépendant du TIB
    def self.dimanche_ferie(heures_dim:, heures_ferie:)
      total_heures = BigDecimal(heures_dim.to_s) + BigDecimal(heures_ferie.to_s)
      (total_heures * TAUX_HORAIRE_IDJF).round(2)
    end
  end
end
