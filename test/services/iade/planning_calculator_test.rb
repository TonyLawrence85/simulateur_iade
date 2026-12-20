# frozen_string_literal: true

require "test_helper"

module Iade
  class PlanningCalculatorTest < ActiveSupport::TestCase
    # Infirmier, échelon 5 : traitement 2 417,08 € + résidence 72,51 € (fiche 12 du guide
    # développeur). Base horaire 16,4149 € → coupée à 16,41 €, puis chaque taux dérive de la
    # valeur déjà coupée précédente — jamais recalculé depuis la base brute.
    test "truncates the hourly rate in four steps, matching the infirmier payslip example" do
      jour = PlanningCalculator.taux_hs(:jour, tib_mensuel: "2417.08", ir_mensuel: "72.51")
      nuit = PlanningCalculator.taux_hs(:nuit, tib_mensuel: "2417.08", ir_mensuel: "72.51")
      dim_jf = PlanningCalculator.taux_hs(:dim_jf, tib_mensuel: "2417.08", ir_mensuel: "72.51")

      assert_equal BigDecimal("20.67"), jour
      assert_equal BigDecimal("41.34"), nuit
      assert_equal BigDecimal("34.45"), dim_jf
    end

    # IADE 2e grade, échelon 3 : traitement 3 027,51 € + résidence 90,83 €.
    test "matches the IADE grade 2 échelon 3 example" do
      assert_equal BigDecimal("51.80"),
                   PlanningCalculator.taux_hs(:nuit, tib_mensuel: "3027.51", ir_mensuel: "90.83")
    end

    # IADE 2e grade, échelon 4 : traitement 3 189,96 € + résidence 95,70 € — l'exemple de la
    # fiche 14 (carte carrière vs. ligne de résultat devaient afficher 54,58 € et 54,59 € avant
    # la correction).
    test "matches the IADE grade 2 échelon 4 example used to detect the duplicated rate bug" do
      assert_equal BigDecimal("54.58"),
                   PlanningCalculator.taux_hs(:nuit, tib_mensuel: "3189.96", ir_mensuel: "95.70")
    end

    test "base_horaire is not truncated, unlike taux_hs" do
      base = PlanningCalculator.base_horaire(tib_mensuel: "2417.08", ir_mensuel: "72.51")

      assert_in_delta 16.4149, base, 0.0001
    end
  end
end
