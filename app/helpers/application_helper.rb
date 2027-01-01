module ApplicationHelper
  GRADE_LABELS = {
    "grade1" => "IADE 1er grade", "grade2" => "IADE 2e grade",
    "ide_grade1" => "IDE grade 1", "ide_grade2" => "IDE grade 2",
    "as_grade1" => "AS classe normale", "as_grade2" => "AS classe supérieure"
  }.freeze

  PROFESSION_LABELS = {
    "iade" => "IADE — Infirmier Anesthésiste",
    "ide" => "IDE — Infirmier Diplômé d'État",
    "as" => "AS — Aide-Soignant(e)"
  }.freeze

  def grade_label(code)
    GRADE_LABELS[code] || code
  end

  def profession_label(code)
    PROFESSION_LABELS[code] || code
  end

  # Miroir exact de GRADE_OPTIONS dans simulation_controller.js — rendu ici pour que le <select>
  # grade ait déjà la bonne option sélectionnée au premier affichage (sans ça, _initGradeOptions
  # partait d'un <select> vide et retombait toujours sur la 1ère option, donc toujours grade1).
  GRADE_OPTIONS_BY_PROFESSION = {
    "iade" => [["1er grade", "grade1"], ["2ème grade", "grade2"]],
    "as"   => [["Classe normale", "as_grade1"], ["Classe supérieure", "as_grade2"]],
    "ide"  => [["Grade 1", "ide_grade1"], ["Grade 2", "ide_grade2"]]
  }.freeze

  def grade_options_for(profession)
    GRADE_OPTIONS_BY_PROFESSION[profession] || GRADE_OPTIONS_BY_PROFESSION["iade"]
  end

  # Même famille de codes que Iade::PayslipCalculator#hs_exonerees_brut_total (fiche 8) :
  # détermine si la page résultat doit proposer le champ "cumul heures sup antérieures".
  HS_EXONEREES_CODES = %w[IT5 IT7 DHN IT8 TP7 TP8 GAR].freeze

  def hs_exonerees_brut_total(result)
    result.lines.select { |l| l[:type] == :brut && HS_EXONEREES_CODES.include?(l[:code]) }
          .sum { |l| l[:montant] }
  end
end
