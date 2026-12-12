// Script déclaratif du mode guidé (chat à boutons) — Lot 2.
//
// Chaque nœud ne fait que RE-PRÉSENTER un champ qui existe déjà dans le formulaire classique
// (steps 0 à 6) : le contrôleur de chat lit/écrit sur le même <input>/<select>/radio réel et
// déclenche les mêmes événements `input`/`change` déjà câblés dans simulation_controller.js.
// Aucune règle métier n'est dupliquée ici — les conditions `when` recopient simplement les
// `data-visible-when`/chaînes de radios déjà présentes dans les partials steps/_step_*.html.erb.
//
// Types de nœud :
//  - "choice"   : boutons générés depuis les <option> d'un <select> ou les valeurs d'un groupe
//                 de radios réel (field), ou depuis `options` explicite pour un nœud sans champ
//                 réel (ex. want_pas, qui ne fait que révéler un bloc du formulaire).
//  - "number" / "date" / "month" / "time" / "text" : un champ libre, min/max/step/placeholder
//                 copiés depuis l'élément réel.
//  - "confirm"  : une case à cocher, un seul bouton "Je confirme".
//  - "absences" : sous-flux répétable, traité spécifiquement par le contrôleur (pas de champ
//                 unique — une liste dynamique de cartes, cf. _runAbsenceFlow).
export const SIMULATION_CHAT_SCRIPT = [
  // ── Période ──────────────────────────────────────────────────
  {
    id: "mois_paie", type: "month", field: "simulation_session[mois_paie]", required: true,
    text: "Pour quel mois voulez-vous calculer la paie ?",
    hint: "Les décalages de paie AP-HP (nuits, heures sup...) seront calculés automatiquement."
  },

  // ── Situation professionnelle ────────────────────────────────
  {
    id: "profession", type: "choice", field: "simulation_session[profession]", required: true,
    text: "Quelle est votre profession ?"
  },
  {
    id: "statut", type: "choice", field: "simulation_session[statut]", required: true,
    text: "Quel est votre statut administratif ?"
  },
  {
    id: "grade", type: "choice", field: "simulation_session[grade]", required: true,
    text: "Quel est votre grade ?"
  },
  {
    id: "echelon", type: "choice", field: "simulation_session[echelon]", required: true,
    text: "Quel est votre échelon actuel ?"
  },
  {
    id: "quotite", type: "choice", field: "simulation_session[quotite]", required: true,
    text: "Quelle est votre quotité de travail ?"
  },
  {
    id: "heure_debut_service", type: "time", field: "simulation_session[heure_debut_service]", required: true,
    text: "À quelle heure commence votre service ?",
    hint: "Détermine si vos heures sup tombent en période de jour ou de nuit."
  },
  {
    id: "heure_fin_service", type: "time", field: "simulation_session[heure_fin_service]", required: true,
    text: "À quelle heure finit votre service ?",
    hint: "La période de nuit AP-HP est de 21h à 6h."
  },
  {
    id: "date_entree_echelon", type: "date", field: "simulation_session[date_entree_echelon]",
    text: "Connaissez-vous la date de prise d'effet de votre échelon actuel ?",
    hint: "Optionnel — sert uniquement à estimer la date de votre prochain échelon."
  },

  // ── Résidence administrative ─────────────────────────────────
  {
    id: "departement_code", type: "choice", field: "simulation_session[departement_code]", required: true,
    text: "Dans quel département travaillez-vous ?",
    hint: "Détermine votre indemnité de résidence (BR0)."
  },
  {
    id: "nb_enfants_sft", type: "choice", field: "simulation_session[nb_enfants_sft]", required: true,
    text: "Combien d'enfants ouvrent droit au supplément familial de traitement (SFT) ?"
  },

  // ── NBI et indemnités fixes ───────────────────────────────────
  {
    id: "nbi_points", type: "choice", field: "simulation_session[nbi_points]", required: true,
    text: "Avez-vous des points de NBI (nouvelle bonification indiciaire) ?",
    hint: "Cherchez « BONIFICATION IND. » (code KB1) sur un bulletin récent."
  },
  {
    id: "has_dtc", type: "choice", field: "has_dtc", required: true,
    text: "Avez-vous une ligne DTC ou DTF sur votre bulletin de salaire ?"
  },
  {
    id: "dtc_montant", type: "number", field: "simulation_session[dtc_montant]",
    when: a => a.has_dtc === "oui",
    text: "Quel est le montant de cette ligne DTC/DTF sur votre dernier bulletin ?"
  },

  // ── Transport (WT1) ───────────────────────────────────────────
  {
    id: "wt1_a_abonnement", type: "choice", field: "simulation_session[wt1_a_abonnement]", required: true,
    text: "Avez-vous un abonnement de transport en commun pour venir travailler ?"
  },
  {
    id: "type_navigo", type: "choice", field: "simulation_session[type_navigo]",
    when: a => a.wt1_a_abonnement === "oui",
    text: "Quel abonnement utilisez-vous ?"
  },
  {
    id: "wt1_zones", type: "choice", field: "simulation_session[wt1_zones]",
    when: a => a.wt1_a_abonnement === "oui" && a.type_navigo !== "autre",
    text: "Quelles zones sont nécessaires pour votre trajet domicile-travail ?"
  },
  {
    id: "wt1_montant", type: "number", field: "simulation_session[wt1_montant]",
    when: a => a.wt1_a_abonnement === "oui" && a.type_navigo === "autre",
    text: "Quel est le montant mensuel de votre abonnement (d'après votre justificatif) ?"
  },
  {
    id: "wt1_nuit_eligible", type: "choice", field: "simulation_session[wt1_nuit_eligible]",
    when: a => a.wt1_a_abonnement === "oui",
    text: "Votre profil AP-HP est-il reconnu comme personnel de nuit (ou alternance jour/nuit), ouvrant droit au remboursement à 100% ?",
    hint: "« Je ne sais pas » applique un calcul prudent à 75%."
  },

  // ── Absences ──────────────────────────────────────────────────
  { id: "absences", type: "absences" },

  // ── Activité du mois ──────────────────────────────────────────
  {
    id: "confirm_decalage", type: "confirm", field: "simulation_session[confirm_decalage]", required: true,
    text: "Petit rappel avant de continuer : les nuits (JMA) et dimanches/jours fériés se déclarent avec l'activité de M−1 ; les heures sup (IT7/DHN) et le greffe/transplantation (TP7/TP8) avec l'activité de M−2.",
    hint: "Vous confirmez avoir ça en tête pour la suite ?"
  },
  {
    id: "heures_nuit", type: "number", field: "simulation_session[heures_nuit]",
    text: "Combien d'heures de nuit (entre 21h et 6h) avez-vous travaillées le mois dernier (M−1) ?"
  },
  {
    id: "xrn_eligible", type: "choice", field: "simulation_session[xrn_eligible]", required: true,
    text: "Votre profil AP-HP ouvre-t-il droit aux tickets restaurant pour les nuits travaillées ?"
  },
  {
    id: "xrn_nb_nuits", type: "number", field: "simulation_session[xrn_nb_nuits]",
    when: a => a.xrn_eligible === "oui",
    text: "Combien de nuits ouvrant droit au ticket restaurant avez-vous effectuées le mois dernier (M−1) ?"
  },
  {
    id: "heures_dimanche", type: "number", field: "simulation_session[heures_dimanche]",
    text: "Combien d'heures avez-vous travaillées un dimanche le mois dernier (M−1) ?"
  },
  {
    id: "heures_ferie", type: "number", field: "simulation_session[heures_ferie]",
    text: "Combien d'heures avez-vous travaillées un jour férié le mois dernier (M−1) ?"
  },
  {
    id: "hs_m2_nuit", type: "number", field: "simulation_session[hs_m2_nuit]",
    text: "Combien d'heures supplémentaires de nuit avez-vous effectuées (activité de M−2) ?"
  },
  {
    id: "hs_m2_dimanche", type: "number", field: "simulation_session[hs_m2_dimanche]",
    text: "Combien d'heures supplémentaires un dimanche avez-vous effectuées (M−2) ?"
  },
  {
    id: "hs_m2_ferie", type: "number", field: "simulation_session[hs_m2_ferie]",
    text: "Combien d'heures supplémentaires un jour férié avez-vous effectuées (M−2) ?"
  },
  {
    id: "hs_m2_jour", type: "number", field: "simulation_session[hs_m2_jour]",
    text: "Combien d'heures supplémentaires de jour avez-vous effectuées (M−2) ?"
  },
  {
    id: "tp7_heures", type: "number", field: "simulation_session[tp7_heures]",
    when: a => a.profession === "iade",
    text: "Combien d'heures de greffe/transplantation de nuit sur M−2 ?"
  },
  {
    id: "tp8_heures", type: "number", field: "simulation_session[tp8_heures]",
    when: a => a.profession === "iade",
    text: "Combien d'heures de greffe/transplantation dimanche ou jour férié sur M−2 ?"
  },

  // ── Primes variables ──────────────────────────────────────────
  {
    id: "montant_psr", type: "number", field: "simulation_session[montant_psr]",
    text: "Quel est le montant de votre prime de service (PSR), si versée ce mois-ci ?",
    hint: "Versée en juin et décembre à l'AP-HP. Laissez vide sinon."
  },
  {
    id: "montant_lsu", type: "number", field: "simulation_session[montant_lsu]",
    text: "Quel est le montant de votre indemnité exceptionnelle (LSU), si versée ce mois-ci ?"
  },
  {
    id: "ft1_mode", type: "choice", field: "simulation_session[ft1_mode]",
    when: a => ["iade", "ide"].includes(a.profession),
    text: "Avez-vous une indemnité de tutorat stagiaire (IDE/IADE) ce mois-ci ? Comment voulez-vous la saisir ?"
  },
  {
    id: "ft1_semaines", type: "number", field: "simulation_session[ft1_semaines]",
    when: a => ["iade", "ide"].includes(a.profession) && a.ft1_mode && a.ft1_mode !== "montant",
    text: "Combien de semaines de tutorat avez-vous validées (54 € / semaine) ?"
  },
  {
    id: "ft1_montant", type: "number", field: "simulation_session[ft1_montant]",
    when: a => ["iade", "ide"].includes(a.profession) && a.ft1_mode === "montant",
    text: "Quel est le montant de l'indemnité de tutorat observé sur votre bulletin ?"
  },
  {
    id: "nb_gardes", type: "number", field: "simulation_session[nb_gardes]",
    when: a => a.profession === "iade",
    text: "Combien de gardes avez-vous effectuées (activité de M−2) ?"
  },
  {
    id: "heures_par_garde", type: "number", field: "simulation_session[heures_par_garde]",
    when: a => a.profession === "iade" && a.nb_gardes && Number(a.nb_gardes) > 0,
    text: "Combien d'heures équivalentes par garde ?",
    hint: "Par défaut 4h (Bichat) — à adapter selon votre service."
  },
  {
    id: "heures_weekend_garde", type: "number", field: "simulation_session[heures_weekend_garde]",
    when: a => a.profession === "iade",
    text: "Combien d'heures de weekend de garde avez-vous effectuées (M−2) ?"
  },

  // ── Retenues personnelles / PAS ───────────────────────────────
  {
    id: "want_pas", type: "choice", field: null, required: true,
    options: [{ value: "non", label: "Non" }, { value: "oui", label: "Oui" }],
    text: "Voulez-vous aussi estimer votre prélèvement à la source (PAS) ?",
    hint: "Facultatif — le résultat principal est le net avant PAS.",
    action: (value, ctx) => {
      if (value === "oui") ctx.form.querySelector('[data-simulation-target="pasReveal"] button')?.click()
    }
  },
  {
    id: "taux_pas", type: "number", field: "simulation_session[taux_pas]",
    when: a => a.want_pas === "oui",
    text: "Quel est votre taux personnalisé de prélèvement à la source (ligne Q60 du bulletin) ?"
  },
  {
    id: "cumul_hs_brut_anterieur", type: "number", field: "simulation_session[cumul_hs_brut_anterieur]",
    when: a => a.want_pas === "oui",
    text: "Cumul de vos heures sup. brutes depuis janvier (hors mois en cours), si vous en faites beaucoup ?",
    hint: "L'exonération fiscale des heures sup est plafonnée à 7 500 €/an. Laissez vide si non concerné."
  }
]
