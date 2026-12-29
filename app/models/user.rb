class User < ApplicationRecord
  devise :database_authenticatable, :registerable,
         :recoverable, :rememberable, :validatable

  has_many :simulation_sessions, dependent: :destroy
  has_many :carriere_simulations, dependent: :destroy

  # Champs du profil agent (fiche 1) réellement destinés à être soumis avec le formulaire —
  # distinct de `simulation_defaults` qui inclut aussi profession/date_entree_echelon/horaires,
  # lesquels ne sont pas des colonnes de `simulation_sessions` (ils ne sont reproposés que via
  # les champs `user[...]` dédiés du formulaire, cf. fiche 1 point 3 et fiche 19).
  def simulation_defaults # rubocop:disable Metrics/MethodLength,Metrics/PerceivedComplexity
    {
      profession: profession || "iade",
      grade: grade || "grade1",
      echelon: echelon          || 1,
      quotite: quotite          || 1.0,
      departement_code: departement_code || "75",
      nb_enfants_sft: self.nb_enfants_sft || 0, # rubocop:disable Style/RedundantSelf
      nbi_points: nbi_points || 0,
      iss_montant: iss_montant,
      dtc_montant: dtc_montant,
      wt1_montant: wt1_montant,
      wt1_a_abonnement: wt1_a_abonnement,
      wt1_zones: wt1_zones,
      wt1_nuit_eligible: wt1_nuit_eligible,
      type_navigo: type_navigo || "mensuel",
      taux_pas: taux_pas,
      mutuelle: mutuelle,
      statut: statut || "titulaire",
      garde_alternee: garde_alternee || false,
      type_cycle: type_cycle || "7h36",
      date_entree_echelon: date_entree_echelon,
      ft9_actif: ft9_actif || false,
      ft9_montant: ft9_montant,
      soins_critiques: soins_critiques || false
    }
  end

  # Un profil "a déjà répondu" uniquement s'il a déjà terminé une simulation (fiche 1 point 6 :
  # "Première visite, sans profil : rien ne change") — sinon `simulation_defaults` ne renvoie
  # que des valeurs par défaut sans signification pour cet agent.
  def profile_completed?
    profile_completed_at.present?
  end

  PROFILE_FIELDS = %i[
    profession statut grade echelon quotite departement_code nb_enfants_sft
    nbi_points dtc_montant wt1_montant wt1_a_abonnement wt1_zones wt1_nuit_eligible
    type_navigo taux_pas mutuelle garde_alternee type_cycle date_entree_echelon
    horaire_soir_debut horaire_soir_fin horaire_nuit_debut horaire_nuit_fin
    ft9_actif ft9_montant soins_critiques encadre_etudiants
  ].freeze

  # Rappelé par SimulationsController#create après une simulation réussie (fiche 1 point 3) :
  # recopie dans le profil les champs soumis qui s'y trouvent, puis marque le profil complet.
  def update_profile_from_simulation!(simulation, agent_profil_params = {})
    values = PROFILE_FIELDS.index_with { |f| simulation.public_send(f) if simulation.respond_to?(f) }
    values.merge!(agent_profil_params.slice(*PROFILE_FIELDS.map(&:to_s)).symbolize_keys)
    values[:profile_completed_at] = Time.current
    update!(values.compact)
  end
end
