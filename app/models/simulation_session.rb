class SimulationSession < ApplicationRecord
  belongs_to :user
  has_one_attached :bulletin_pdf

  STATUTS     = %w[titulaire stagiaire contractuel].freeze
  GRADES      = %w[grade1 grade2 as_grade1 as_grade2 ide_grade1 ide_grade2].freeze
  PROFESSIONS = %w[iade ide as].freeze

  validates :mois_paie,        presence: true, format: { with: /\A\d{4}-\d{2}\z/ }
  validates :profession,       presence: true, inclusion: { in: PROFESSIONS }
  validates :statut,           presence: true, inclusion: { in: STATUTS }
  validates :grade,            presence: true, inclusion: { in: GRADES }
  validates :echelon,          presence: true, inclusion: { in: 1..11 }
  validates :quotite,          presence: true, numericality: { greater_than: 0, less_than_or_equal_to: 1 }
  validates :departement_code, presence: true
  validates :taux_pas,          numericality: { greater_than_or_equal_to: 0 }, allow_nil: true
  validates :confirm_decalage,  acceptance: { accept: ["1", true] }
  validates :token,             presence: true, uniqueness: true
  validate  :mois_paie_not_in_the_future

  before_validation :generate_token, on: :create
  before_validation :compute_absence_totals

  scope :recent, -> { order(created_at: :desc) }

  def simulate!
    Iade::PayslipCalculator.call(simulation_params)
  end

  def simulation_params
    attributes.symbolize_keys.slice(
      :mois_paie, :profession, :statut, :grade, :echelon, :quotite,
      :departement_code, :nb_enfants_sft, :nbi_points,
      :iss_montant, :dtc_montant, :wt1_montant,
      :taux_pas, :mutuelle, :garde_alternee,
      :xrn_eligible, :xrn_nb_nuits,
      :heures_nuit, :heures_dimanche, :heures_ferie, :jw0_regul_heures,
      :hs_m2_nuit, :hs_m2_dimanche, :hs_m2_ferie, :hs_m2_jour, :cumul_hs_brut_anterieur,
      :tp7_heures, :tp8_heures,
      :montant_psr, :jours_absence_psr, :montant_lsu,
      :montant_primes_diverses,
      :ft1_mode, :ft1_montant, :ft1_semaines,
      :ft9_actif, :ft9_montant,
      :nb_gardes, :heures_par_garde, :heures_weekend_garde,
      :jours_carence, :jours_cmo90, :jours_cmo50,
      :jours_clm_cld_plein, :jours_clm_cld_demi, :jours_anr,
      :date_entree_echelon,
      :heure_debut_service, :heure_fin_service,
      :nb_matins, :nb_apres_midi, :nb_soirs, :nb_nuits,
      :soins_critiques,
      :type_navigo, :navigo_montant_annuel,
      :wt1_a_abonnement, :wt1_zones, :wt1_nuit_eligible,
      :simulate_fmd, :fmd_mode, :fmd_jours_annee
    )
  end

  def to_param
    token
  end

  private

  def generate_token
    self.token ||= SecureRandom.urlsafe_base64(16)
  end

  # Un bulletin de paie n'existe que pour un mois déjà écoulé (ou en cours) : on ne peut pas
  # vérifier un bulletin qui n'a pas encore été émis.
  def mois_paie_not_in_the_future
    return if mois_paie.blank? || !mois_paie.match?(/\A\d{4}-\d{2}\z/)
    return if mois_paie <= Date.current.strftime("%Y-%m")

    errors.add(:mois_paie, "ne peut pas être un mois à venir : le bulletin correspondant n'existe pas encore")
  end

  def compute_absence_totals
    result = Iade::AbsenceEntriesResolver.new(absences: absences, mois_paie: mois_paie).call
    self.jours_carence       = result.jours_carence
    self.jours_cmo90         = result.jours_cmo90
    self.jours_cmo50         = result.jours_cmo50
    self.jours_clm_cld_plein = result.jours_clm_cld_plein
    self.jours_clm_cld_demi  = result.jours_clm_cld_demi
    self.jours_anr           = result.jours_anr
  end
end
