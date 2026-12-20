// Script déclaratif du mode guidé (chat à boutons) — Lot 2, étendu Lot 3 (synergie OCR/retour en
// arrière) et par la refonte "19 fiches" (guide développeur, 16/12/2026) : profil agent persistant
// (fiche 1), événements du mois à cocher (fiche 2), mois en toutes lettres (fiche 3), jargon de
// codes de paie retiré des questions visibles (fiche 4), « Je ne sais pas » partout (fiche 5),
// primes de poste regroupées (fiche 6), PSR/LSU calculées automatiquement (fiche 7), impôt déplacé
// après le résultat (fiche 8), NBI retirée pour l'IADE titulaire (fiche 15), gardes/greffe/horaires
// retirés pour l'IADE (fiche 16), grilles/libellés IDE corrigés (fiches 17/18), nuit comptée depuis
// les horaires pour IDE/AS (fiche 19).
//
// Chaque nœud ne fait que RE-PRÉSENTER un champ qui existe déjà dans le formulaire classique
// (steps 0 à 6) : le contrôleur de chat lit/écrit sur le même <input>/<select>/radio réel et
// déclenche les mêmes événements `input`/`change` déjà câblés dans simulation_controller.js.
// Aucune règle métier n'est dupliquée ici — les conditions `when` recopient simplement les
// `data-visible-when`/chaînes de radios déjà présentes dans les partials steps/_step_*.html.erb.
//
// `text`, `hint` et `options` peuvent être une valeur statique OU une fonction `(answers) => valeur`
// (fiche 3 : mois en clair dépendant d'une réponse précédente ; fiche 2 : libellés des événements).
//
// Types de nœud :
//  - "choice"   : boutons générés depuis les <option> d'un <select> ou les valeurs d'un groupe
//                 de radios réel (field), ou depuis `options` explicite pour un nœud sans champ
//                 réel.
//  - "multi"    : plusieurs cases à cocher, un bouton "Valider" (fiche 2, fiche 6).
//  - "number" / "date" / "month" / "time" / "text" : un champ libre, min/max/step/placeholder
//                 copiés depuis l'élément réel.
//  - "confirm"  : une case à cocher, un seul bouton "Je confirme".
//  - "absences" : sous-flux répétable, traité spécifiquement par le contrôleur (pas de champ
//                 unique — une liste dynamique de cartes, cf. _runAbsenceFlow).
//
// `nsp: true` ajoute un bouton « Je ne sais pas » à un nœud "choice" (fiche 5) : la question est
// notée dans une liste "à vérifier sur votre bulletin" plutôt que de bloquer l'agent, le calcul se
// poursuit avec la valeur par défaut déjà présente dans le champ réel.

// "2026-12", -2 → "octobre 2026" (fiche 3).
export function moisEnClair(moisPaie, decalage = 0) {
  if (!moisPaie) return ""
  const [annee, mois] = moisPaie.split("-").map(Number)
  const d = new Date(annee, mois - 1 + decalage, 1)
  return new Intl.DateTimeFormat("fr-FR", { month: "long", year: "numeric" }).format(d)
}

// Minutes d'un service "HH:MM"-"HH:MM" comprises entre 21h et 6h le lendemain (fiche 19).
// Le service peut chevaucher minuit (ex. 21h30-06h30) ou non (ex. 14h-21h30, 02h-06h).
export function minutesDeNuit(debut, fin) {
  if (!debut || !fin) return 0
  const toMin = t => {
    const [h, m] = t.split(":").map(Number)
    return h * 60 + m
  }
  const start = toMin(debut)
  let end = toMin(fin)
  if (end <= start) end += 1440
  const overlap = (aDebut, aFin, bDebut, bFin) => Math.max(0, Math.min(aFin, bFin) - Math.max(aDebut, bDebut))
  const NUIT_DEBUT = 21 * 60
  const NUIT_FIN = 30 * 60 // 6h le lendemain, sur l'axe des minutes du service
  return overlap(start, end, NUIT_DEBUT, NUIT_FIN) + overlap(start, end, NUIT_DEBUT - 1440, NUIT_FIN - 1440)
}

const IADE_IDE = a => ["iade", "ide"].includes(a.profession)

export const SIMULATION_CHAT_SCRIPT = [
  // ── Profil (une seule fois, gardé dans le profil — fiche 1) ──────────────
  // `profile: true` marque les nœuds que _runProfileIntro saute silencieusement (sans bulle)
  // pour un agent qui a déjà un profil enregistré (fiche 1 point 4).
  {
    id: "profession", type: "choice", field: "simulation_session[profession]", required: true,
    profile: true, text: "Quelle est votre profession ?"
  },
  {
    id: "statut", type: "choice", field: "simulation_session[statut]", required: true,
    profile: true, text: "Quel est votre statut administratif ?"
  },
  {
    id: "grade", type: "choice", field: "simulation_session[grade]", required: true, nsp: true,
    blocking: true, blockingHint: "Regardez le haut de votre bulletin : le grade et l'échelon y sont écrits.",
    profile: true, text: "Quel est votre grade ?",
    hint: a => (a.profession === "ide"
      ? "Il est écrit en haut de votre bulletin, par exemple ISGS IDE GRADE 1."
      : undefined)
  },
  {
    id: "echelon", type: "choice", field: "simulation_session[echelon]", required: true, nsp: true,
    blocking: true, blockingHint: "Regardez le haut de votre bulletin : le grade et l'échelon y sont écrits.",
    profile: true, text: "Quel est votre échelon actuel ?"
  },
  {
    id: "date_entree_echelon", type: "date", field: "simulation_session[date_entree_echelon]",
    profile: true, text: "Connaissez-vous la date de prise d'effet de votre échelon actuel ?",
    hint: "Optionnel — sert uniquement à estimer la date de votre prochain échelon."
  },
  {
    id: "quotite", type: "choice", field: "simulation_session[quotite]", required: true,
    profile: true, text: "Quelle est votre quotité de travail ?"
  },
  {
    id: "departement_code", type: "choice", field: "simulation_session[departement_code]", required: true,
    profile: true, text: "Dans quel département travaillez-vous ?",
    hint: "Indiquez le lieu de travail, pas le domicile."
  },
  {
    id: "nb_enfants_sft", type: "choice", field: "simulation_session[nb_enfants_sft]", required: true,
    profile: true, text: "Combien d'enfants à charge avez-vous ?"
  },
  {
    id: "nbi_points", type: "choice", field: "simulation_session[nbi_points]", required: true, nsp: true,
    nspLabel: "NBI non comptée",
    profile: true, when: a => !(a.profession === "iade" && a.statut === "titulaire"),
    text: "Avez-vous des points de NBI ?",
    hint: "Cherchez la ligne « BONIFICATION IND. » sur un bulletin récent."
  },
  {
    id: "has_dtc", type: "choice", field: "has_dtc", required: true, nsp: true,
    nspLabel: "Ligne IND COMP CSG non comptée",
    profile: true, text: "Avez-vous une ligne « IND COMP CSG » sur votre bulletin ?"
  },
  {
    id: "dtc_montant", type: "number", field: "simulation_session[dtc_montant]",
    profile: true, when: a => a.has_dtc === "oui",
    text: "Quel est le montant de la ligne « IND COMP CSG » ?"
  },
  {
    id: "wt1_a_abonnement", type: "choice", field: "simulation_session[wt1_a_abonnement]", required: true,
    profile: true, text: "Avez-vous un abonnement de transport en commun pour venir travailler ?"
  },
  {
    id: "type_navigo", type: "choice", field: "simulation_session[type_navigo]",
    profile: true, when: a => a.wt1_a_abonnement === "oui",
    text: "Quel abonnement utilisez-vous ?"
  },
  {
    id: "wt1_zones", type: "choice", field: "simulation_session[wt1_zones]",
    profile: true, when: a => a.wt1_a_abonnement === "oui" && a.type_navigo !== "autre",
    text: "Quelles zones sont nécessaires pour votre trajet domicile-travail ?"
  },
  {
    id: "wt1_montant", type: "number", field: "simulation_session[wt1_montant]",
    profile: true, when: a => a.wt1_a_abonnement === "oui" && a.type_navigo === "autre",
    text: "Quel est le montant mensuel de votre abonnement (d'après votre justificatif) ?"
  },
  {
    id: "wt1_nuit_eligible", type: "choice", field: "simulation_session[wt1_nuit_eligible]",
    profile: true, when: a => a.wt1_a_abonnement === "oui",
    text: "Votre profil AP-HP est-il reconnu comme personnel de nuit (ou alternance jour/nuit), ouvrant droit au remboursement à 100% ?",
    hint: "« Je ne sais pas » applique un calcul prudent à 75%."
  },
  // Horaires : pour l'IADE, les deux questions disparaissent (le formulaire garde ses valeurs
  // par défaut, l'envoi reste valide) ; pour l'infirmier et l'aide-soignant, elles changent de
  // rôle (fiche 19) — on détermine seulement si l'agent a des services du soir/de nuit, et avec
  // quels horaires, pour que le mode guidé calcule ensuite les heures de nuit lui-même.
  {
    id: "a_horaires_soir_nuit", type: "choice", field: null, required: true,
    profile: true, when: a => a.profession !== "iade",
    text: "Vous arrive-t-il de finir après 21h ou de commencer avant 6h ?",
    options: [{ value: "non", label: "Non" }, { value: "oui", label: "Oui" }]
  },
  {
    id: "horaire_soir_debut", type: "time", field: "user[horaire_soir_debut]",
    profile: true, when: a => a.profession !== "iade" && a.a_horaires_soir_nuit === "oui",
    text: "Votre horaire du soir : à quelle heure commence-t-il ?"
  },
  {
    id: "horaire_soir_fin", type: "time", field: "user[horaire_soir_fin]",
    profile: true, when: a => a.profession !== "iade" && a.a_horaires_soir_nuit === "oui",
    text: "Et à quelle heure finit-il ?"
  },
  {
    id: "horaire_nuit_debut", type: "time", field: "user[horaire_nuit_debut]",
    profile: true, when: a => a.profession !== "iade" && a.a_horaires_soir_nuit === "oui",
    text: "Avez-vous aussi un horaire de nuit ? À quelle heure commence-t-il ?",
    hint: "Laissez vide si vous n'avez que des services du soir."
  },
  {
    id: "horaire_nuit_fin", type: "time", field: "user[horaire_nuit_fin]",
    profile: true, when: a => a.profession !== "iade" && a.a_horaires_soir_nuit === "oui" && a.horaire_nuit_debut,
    text: "Et à quelle heure finit-il ?"
  },
  // Primes de poste (fiche 6) : une seule question à cocher, posée une fois, gardée au profil.
  {
    id: "concerne", type: "multi", field: null, required: true,
    profile: true, text: "Qu'est-ce qui vous concerne ?",
    hint: "Plusieurs cases possibles.",
    options: a => [
      { value: "tuteur", label: "Je suis tuteur de service" },
      { value: "soins_critiques", label: "Je travaille en soins critiques" },
      ...(IADE_IDE(a) ? [{ value: "etudiants", label: "J'encadre parfois des étudiants" }] : []),
      { value: "rien", label: "Rien de tout cela" }
    ],
    fieldsMap: {
      tuteur: "simulation_session[ft9_actif]",
      soins_critiques: "simulation_session[soins_critiques]",
      etudiants: "user[encadre_etudiants]"
    }
  },

  // ── Chaque mois ───────────────────────────────────────────────────────
  {
    id: "mois_paie", type: "month", field: "simulation_session[mois_paie]", required: true,
    text: "Pour quel mois voulez-vous calculer la paie ?",
    hint: "Les décalages de paie AP-HP (nuits, heures sup...) seront calculés automatiquement."
  },
  // Changement d'échelon (fiche 1, point 7) : posée uniquement quand mois_paie atteint la date
  // estimée du prochain échelon (calculée par le contrôleur via _calcCarriere, pas ici).
  {
    id: "echelon_change_confirm", type: "choice", field: null, nsp: true,
    nspLabel: a => `Passage à l'échelon ${a._echelonSuivant} non confirmé`,
    when: a => a._echelonChangeDue,
    text: a => `Êtes-vous passé à l'échelon ${a._echelonSuivant} ?`,
    options: [{ value: "oui", label: "Oui" }, { value: "non", label: "Non" }]
  },
  {
    id: "evenements", type: "multi", field: null, required: true,
    text: "Que s'est-il passé ?",
    options: a => [
      { value: "absence", label: `J'ai été absent en ${moisEnClair(a.mois_paie)}` },
      { value: "nuit", label: (a.profession !== "iade" && a.a_horaires_soir_nuit === "oui"
        ? `J'ai fait des services du soir ou de nuit en ${moisEnClair(a.mois_paie, -1)}`
        : `J'ai travaillé de nuit en ${moisEnClair(a.mois_paie, -1)}`) },
      { value: "dimanche", label: `J'ai travaillé un dimanche ou un jour férié en ${moisEnClair(a.mois_paie, -1)}` },
      { value: "hs", label: `J'ai fait des heures supplémentaires en ${moisEnClair(a.mois_paie, -2)}` },
      { value: "autre", label: "Autre situation" },
      { value: "rien", label: "Rien de tout cela" }
    ]
  },

  // "absence" → le sous-parcours absences existant, sans sa question Oui/Non (déjà posée ici).
  { id: "absences", type: "absences", when: a => a.evenements?.includes("absence") },

  // "nuit" (IADE, ou IDE/AS sans horaires de profil connus) → saisie directe en heures.
  {
    id: "heures_nuit", type: "number", field: "simulation_session[heures_nuit]", nsp: true,
    when: a => a.evenements?.includes("nuit") && !(a.profession !== "iade" && a.a_horaires_soir_nuit === "oui"),
    text: a => `Combien d'heures avez-vous travaillées entre 21h et 6h en ${moisEnClair(a.mois_paie, -1)} ?`,
    nspLabel: a => `Heures de nuit de ${moisEnClair(a.mois_paie, -1)} non comptées`
  },
  // "nuit" (IDE/AS avec horaires de profil connus) → compte de services, converti en heures par
  // le contrôleur via minutesDeNuit() (fiche 19) ; la suite du calcul ne change pas.
  {
    id: "nb_soirs", type: "number", field: "simulation_session[nb_soirs]", nsp: true,
    when: a => a.evenements?.includes("nuit") && a.profession !== "iade" && a.a_horaires_soir_nuit === "oui",
    text: a => `Combien de services du soir (${a.horaire_soir_debut || "?"} – ${a.horaire_soir_fin || "?"}) en ${moisEnClair(a.mois_paie, -1)} ?`,
    nspLabel: a => `Services du soir de ${moisEnClair(a.mois_paie, -1)} non comptés`
  },
  {
    id: "nb_nuits", type: "number", field: "simulation_session[nb_nuits]", nsp: true,
    when: a => a.evenements?.includes("nuit") && a.profession !== "iade" && a.a_horaires_soir_nuit === "oui" && a.horaire_nuit_debut,
    text: a => `Combien de services de nuit (${a.horaire_nuit_debut} – ${a.horaire_nuit_fin}) en ${moisEnClair(a.mois_paie, -1)} ?`,
    nspLabel: a => `Services de nuit de ${moisEnClair(a.mois_paie, -1)} non comptés`
  },
  {
    id: "xrn_eligible", type: "choice", field: "simulation_session[xrn_eligible]", required: true,
    when: a => a.evenements?.includes("nuit"),
    text: "Votre profil AP-HP ouvre-t-il droit aux tickets restaurant pour les nuits travaillées ?"
  },
  {
    id: "xrn_nb_nuits", type: "number", field: "simulation_session[xrn_nb_nuits]",
    when: a => a.evenements?.includes("nuit") && a.xrn_eligible === "oui",
    text: a => `Pour combien de nuits de ${moisEnClair(a.mois_paie, -1)} avez-vous eu un ticket restaurant ?`
  },

  // "dimanche"
  {
    id: "heures_dimanche", type: "number", field: "simulation_session[heures_dimanche]", nsp: true,
    when: a => a.evenements?.includes("dimanche"),
    text: a => `Combien d'heures avez-vous travaillées un dimanche en ${moisEnClair(a.mois_paie, -1)} ?`,
    nspLabel: a => `Heures de dimanche de ${moisEnClair(a.mois_paie, -1)} non comptées`
  },
  {
    id: "heures_ferie", type: "number", field: "simulation_session[heures_ferie]", nsp: true,
    when: a => a.evenements?.includes("dimanche"),
    text: a => `Même question pour le jour férié, en ${moisEnClair(a.mois_paie, -1)} ?`,
    nspLabel: a => `Heures de jour férié de ${moisEnClair(a.mois_paie, -1)} non comptées`
  },

  // "hs"
  {
    id: "hs_m2_nuit", type: "number", field: "simulation_session[hs_m2_nuit]", nsp: true,
    when: a => a.evenements?.includes("hs"),
    text: a => `Combien d'heures supplémentaires de nuit en ${moisEnClair(a.mois_paie, -2)} ?`,
    nspLabel: a => `Heures supplémentaires de nuit de ${moisEnClair(a.mois_paie, -2)} non comptées`
  },
  {
    id: "hs_m2_dimanche", type: "number", field: "simulation_session[hs_m2_dimanche]", nsp: true,
    when: a => a.evenements?.includes("hs"),
    text: a => `Combien d'heures supplémentaires un dimanche en ${moisEnClair(a.mois_paie, -2)} ?`,
    nspLabel: a => `Heures supplémentaires de dimanche de ${moisEnClair(a.mois_paie, -2)} non comptées`
  },
  {
    id: "hs_m2_ferie", type: "number", field: "simulation_session[hs_m2_ferie]", nsp: true,
    when: a => a.evenements?.includes("hs"),
    text: a => `Combien d'heures supplémentaires un jour férié en ${moisEnClair(a.mois_paie, -2)} ?`,
    nspLabel: a => `Heures supplémentaires de jour férié de ${moisEnClair(a.mois_paie, -2)} non comptées`
  },
  {
    id: "hs_m2_jour", type: "number", field: "simulation_session[hs_m2_jour]", nsp: true,
    when: a => a.evenements?.includes("hs"),
    text: a => `Combien d'heures supplémentaires de jour en ${moisEnClair(a.mois_paie, -2)} ?`,
    nspLabel: a => `Heures supplémentaires de jour de ${moisEnClair(a.mois_paie, -2)} non comptées`
  },

  // "autre" → encadrement d'étudiant (si signalé au profil), puis bascule vers le formulaire
  // complet pour les gardes, la greffe ou une régularisation (fiche 2, fiche 6, fiche 16).
  {
    id: "ft1_semaines", type: "number", field: "simulation_session[ft1_semaines]",
    when: a => a.evenements?.includes("autre") && a.concerne?.includes("etudiants"),
    text: a => `Combien de semaines de tutorat avez-vous validées en ${moisEnClair(a.mois_paie)} ?`
  },
  {
    id: "autre_formulaire_complet", type: "choice", field: null,
    when: a => a.evenements?.includes("autre"),
    text: "Pour les gardes, la greffe ou une régularisation, continuez dans le formulaire complet. Vos réponses sont conservées.",
    options: [{ value: "ok", label: "Passer au formulaire complet" }],
    action: (_value, ctx) => {
      const expert = ctx.form.querySelector('input[data-mode-radio][value="expert"]')
      if (!expert) return
      expert.checked = true
      expert.dispatchEvent(new Event("change", { bubbles: true }))
    }
  },

  // En juin et décembre seulement (fiche 7) : prime de service et LSU calculées par le serveur,
  // seul un éventuel arrêt est à signaler (le champ montant_psr/montant_lsu n'est plus demandé).
  {
    id: "a_jours_absence_psr", type: "choice", field: null, nsp: true,
    nspLabel: "Jours d'arrêt maladie non confirmés (prime de service)",
    when: a => ["06", "12"].includes(a.mois_paie?.split("-")[1]),
    text: a => {
      const [debut, fin] = a.mois_paie?.split("-")[1] === "06"
        ? [`1er novembre ${Number(a.mois_paie.split("-")[0]) - 1}`, `30 avril ${a.mois_paie.split("-")[0]}`]
        : [`1er mai ${a.mois_paie.split("-")[0]}`, `31 octobre ${a.mois_paie.split("-")[0]}`]
      return `Avez-vous eu des jours d'arrêt maladie entre le ${debut} et le ${fin} ?`
    },
    options: [{ value: "non", label: "Non" }, { value: "oui", label: "Oui" }]
  },
  {
    id: "jours_absence_psr", type: "number", field: "simulation_session[jours_absence_psr]",
    when: a => ["06", "12"].includes(a.mois_paie?.split("-")[1]) && a.a_jours_absence_psr === "oui",
    text: "Combien de jours ?"
  }
]
