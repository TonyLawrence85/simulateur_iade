# frozen_string_literal: true

module Iade
  # Équivalent serveur de moisEnClair (simulation_chat_script.js, fiche 3) : "décembre 2026"
  # plutôt que "2026-12" ou l'ancien jargon de gestionnaire de paie "M-1"/"M-2".
  module MoisEnClair
    def self.call(mois_paie, decalage: 0)
      annee, mois = mois_paie.to_s.split("-").map(&:to_i)
      date = Date.new(annee, mois, 1) >> decalage
      I18n.l(date, format: "%B %Y")
    rescue ArgumentError, TypeError
      mois_paie.to_s
    end
  end
end
