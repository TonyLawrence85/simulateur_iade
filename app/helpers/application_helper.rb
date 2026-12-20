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

  # Même famille de codes que Iade::PayslipCalculator#hs_exonerees_brut_total (fiche 8) :
  # détermine si la page résultat doit proposer le champ "cumul heures sup antérieures".
  HS_EXONEREES_CODES = %w[IT5 IT7 DHN IT8 TP7 TP8 GAR].freeze

  def hs_exonerees_brut_total(result)
    result.lines.select { |l| l[:type] == :brut && HS_EXONEREES_CODES.include?(l[:code]) }
          .sum { |l| l[:montant] }
  end
end
