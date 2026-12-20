# frozen_string_literal: true

require "test_helper"

module Iade
  class PayslipCalculatorTest < ActiveSupport::TestCase
    setup do
      GradeScale.delete_all
      PointValue.delete_all
    end

    test "returns a failure result when required parameters are missing" do
      result = PayslipCalculator.call({})

      assert result.errors.any?
      assert_includes result.errors, "Paramètre manquant : mois_paie"
      assert_includes result.errors, "Paramètre manquant : grade"
      assert_empty result.lines
      assert_equal BigDecimal("0"), result.brut_total
      assert_equal BigDecimal("0"), result.net_paye
    end

    test "builds a basic titular IADE payslip from the fallback grade scale" do
      result = PayslipCalculator.call(base_params)

      assert_empty result.errors
      assert_operator result.brut_total, :>, BigDecimal("0")
      assert_operator result.cotisations_total, :>, BigDecimal("0")
      assert_operator result.net_social, :<, result.brut_total
      assert_equal result.net_social, result.net_avant_pas
      assert_equal result.net_avant_pas, result.net_paye

      assert_line(result, "BT0", type: :brut)
      assert_line(result, "CW1", type: :brut)
      assert_line(result, "LP1", type: :brut)
      assert_line(result, "LPN", type: :brut)
      assert_line(result, "RCN", type: :deduction)
    end

    test "does not add the IADE-specific prime for an IDE" do
      result = PayslipCalculator.call(base_params.merge(profession: "ide"))

      assert_empty result.errors
      assert_line(result, "LP1", type: :brut)
      assert_nil line(result, "LPN")
    end

    test "applies withholding tax after net before PAS" do
      result = PayslipCalculator.call(base_params.merge(taux_pas: "5"))
      q60 = line(result, "Q60")

      assert_empty result.errors
      assert q60
      assert_equal :fiscal, q60[:type]
      assert_operator q60[:montant], :>, BigDecimal("0")
      assert_in_delta(result.net_avant_pas - q60[:montant], result.net_paye, BigDecimal("0.01"))
    end

    test "applies work quota to TIB and automatic IADE primes" do
      full_time = PayslipCalculator.call(base_params)
      part_time = PayslipCalculator.call(base_params.merge(quotite: "0.8"))

      %w[BT0 CW1 LP1 LPN].each do |code|
        assert_in_delta line(full_time, code)[:montant] * BigDecimal("0.8"),
                        line(part_time, code)[:montant], BigDecimal("0.01"),
                        "Expected #{code} to follow the 80% work quota"
      end
      assert_operator part_time.brut_total, :<, full_time.brut_total
    end

    test "adds NBI and its residence allowance when NBI points are present" do
      result = PayslipCalculator.call(base_params.merge(nbi_points: 20))

      assert_empty result.errors
      assert_operator line(result, "KB1")[:montant], :>, BigDecimal("0")
      assert_operator line(result, "KR0")[:montant], :>, BigDecimal("0")
      assert_line(result, "RCB", type: :deduction)
    end

    test "adds NBI family supplement lines for two children" do
      result = PayslipCalculator.call(base_params.merge(nbi_points: 20, nb_enfants_sft: 2))

      assert_empty result.errors
      assert_operator line(result, "CS0")[:montant], :>, BigDecimal("0")
      assert_operator line(result, "KS0")[:montant], :>, BigDecimal("0")
      assert_operator line(result, "KS1")[:montant], :>, BigDecimal("0")
    end

    test "keeps night overtime within IT7 up to the twenty hour monthly contingent" do
      result = PayslipCalculator.call(base_params.merge(hs_m2_nuit: 12))

      assert_empty result.errors
      assert_line(result, "IT7", type: :brut)
      assert_nil line(result, "DHN")
      assert result.warnings.any? { |warning| warning.include?("juin 2026") }
    end

    test "splits night overtime above twenty hours between IT7 and DHN" do
      result = PayslipCalculator.call(base_params.merge(hs_m2_nuit: 25))
      it7 = line(result, "IT7")
      dhn = line(result, "DHN")

      assert_empty result.errors
      assert it7
      assert dhn
      assert_operator it7[:montant], :>, dhn[:montant]
      assert_match(/20\.0h|20h/, it7[:detail])
      assert_match(/5\.0h|5h/, dhn[:detail])
    end

    test "warns and makes the excess overtime taxable once the annual exemption cap is reached" do
      result = PayslipCalculator.call(base_params.merge(
                                        hs_m2_nuit: 25,
                                        cumul_hs_brut_anterieur: "7490",
                                        taux_pas: "5"
                                      ))
      q60 = line(result, "Q60")

      assert_empty result.errors
      assert q60
      assert_equal true, q60[:estimatif]
      assert result.warnings.any? { |warning| warning.include?("7 500") }
      assert_operator q60[:base_imposable], :>, BigDecimal("0")
    end

    test "does not apply IADE-only overtime inputs to an IDE" do
      result = PayslipCalculator.call(base_params.merge(profession: "ide", hs_m2_nuit: 10, tp7_heures: 4))

      assert_empty result.errors
      assert_nil line(result, "TP7")
    end

    test "deducts carence-day absence retenues from brut instead of counting them as cotisations" do
      without_carence = PayslipCalculator.call(base_params)
      with_carence = PayslipCalculator.call(base_params.merge(jours_carence: 3))

      assert_empty with_carence.errors
      assert_line(with_carence, "30A", type: :absence)
      assert_line(with_carence, "30C", type: :absence)

      absence_total = with_carence.lines.select { |l| l[:type] == :absence }.sum { |l| l[:montant] }
      assert_operator absence_total, :>, BigDecimal("0")
      assert_in_delta without_carence.brut_total - absence_total, with_carence.brut_total, BigDecimal("0.02")

      assert_operator with_carence.cotisations_total, :<, without_carence.cotisations_total + absence_total,
                      "Absence retenues must not be counted as cotisations on top of the reduced assiettes"

      rcn_without = line(without_carence, "RCN")[:montant]
      rcn_with = line(with_carence, "RCN")[:montant]
      assert_operator rcn_with, :<, rcn_without, "CNRACL assiette should be reduced by the 30A retenue"
    end

    # Fiche 10 : l'abattement carence de la prime de service retire 1/70e par jour d'arrêt, pas
    # 1/140e. Exemple du guide développeur : prime du semestre 1 362,38 €, 1 jour d'arrêt →
    # abattement 19,46 €, prime payée 1 342,92 €.
    test "deducts PSR carence days at one seventieth, not one hundred fortieth" do
      result = PayslipCalculator.call(base_params.merge(montant_psr: "1362.38", jours_absence_psr: 1))
      psr = line(result, "PSR")

      assert_in_delta 1342.92, psr[:montant], 0.01
      assert_match "/70", psr[:detail]
    end

    # Fiche 11 : la réduction de cotisation sur les heures sup (VR7) vaut 5% du plus petit des
    # deux montants — les heures sup payées ce mois-ci, ou 20% du traitement de base — et n'est
    # plus artificiellement égale à la RAFP.
    test "computes the VR7 overtime contribution reduction as 5% of the capped overtime base" do
      result = PayslipCalculator.call(base_params.merge(heures_weekend_garde: 100))
      vr7 = line(result, "VR7")
      tib = line(result, "BT0")[:montant]
      hs_total = result.lines.select { |l| l[:type] == :brut && %w[GAR IT5 IT7 DHN IT8].include?(l[:code]) }
                        .sum { |l| l[:montant] }

      expected = -[hs_total, tib * BigDecimal("0.20")].min * BigDecimal("0.05")
      assert_in_delta expected, vr7[:montant], 0.01
    end

    # Plafonné (moins d'heures sup, mais sous le plafond de 20% du traitement de base) : la
    # réduction ne doit alors pas être égale à la RAFP, contrairement au cas ci-dessus où les
    # heures sup dépassent le plafond (coïncidence documentée, fiche 11).
    test "the overtime reduction is capped by 20% of the base salary, independently from RAFP" do
      result = PayslipCalculator.call(base_params.merge(heures_weekend_garde: 2))
      vr7 = line(result, "VR7")
      rafp = line(result, "RAF")

      refute_equal rafp[:montant], vr7[:montant].abs
    end

    # Fiche 15 : un IADE titulaire a d'office 15 points de NBI (décret n° 2017-1527), quelle que
    # soit la valeur saisie — la question ne lui est plus posée.
    test "forces 15 NBI points for a titular IADE regardless of the submitted value" do
      result = PayslipCalculator.call(base_params.merge(nbi_points: 0))

      assert_in_delta 73.84, line(result, "KB1")[:montant], 0.01
    end

    # Fiche 7 : exemple du guide développeur — IADE 2e grade, échelon 4 depuis le 01/04/2026,
    # paie de juin 2026, 1 jour d'arrêt entre novembre et avril. Attendu : LSU 564,24 €, PSR
    # 1 342,92 € (avant arrondi au bulletin, qui affiche 1 343 €).
    test "automatically computes PSR and LSU in June from the echelon history" do
      result = PayslipCalculator.call(base_params.merge(
                                         mois_paie: "2026-06", grade: "grade2", echelon: 4,
                                         date_entree_echelon: Date.new(2026, 4, 1),
                                         jours_absence_psr: 1
                                       ))

      assert_in_delta 564.24, line(result, "LSU")[:montant], 0.01
      assert_in_delta 1342.92, line(result, "PSR")[:montant], 0.01
      refute_match(/estimation/i, line(result, "PSR")[:label])
    end

    test "labels December's automatic PSR as an estimation" do
      result = PayslipCalculator.call(base_params.merge(mois_paie: "2026-12", grade: "grade1", echelon: 5))

      assert_match(/estimation/i, line(result, "PSR")[:label])
    end

    test "does not compute PSR or LSU outside of June and December" do
      result = PayslipCalculator.call(base_params.merge(mois_paie: "2026-08"))

      assert_nil line(result, "PSR")
      assert_nil line(result, "LSU")
    end

    test "a manually entered PSR/LSU amount still takes priority over the automatic calculation" do
      result = PayslipCalculator.call(base_params.merge(mois_paie: "2026-06", montant_psr: "500", montant_lsu: "300"))

      assert_in_delta 500, line(result, "PSR")[:montant], 0.01
      assert_in_delta 300, line(result, "LSU")[:montant], 0.01
    end

    test "still honours the submitted NBI points for a non-IADE or non-titulaire agent" do
      ide = PayslipCalculator.call(base_params.merge(profession: "ide", nbi_points: 20))
      contractuel = PayslipCalculator.call(base_params.merge(statut: "contractuel", nbi_points: 0))

      assert_in_delta 98.46, line(ide, "KB1")[:montant], 0.01
      assert_nil line(contractuel, "KB1")
    end

    # ── Contrôle final (section F du guide développeur, 16/12/2026) ──────────
    # Scénarios chiffrés au centime, repris mot pour mot : "le travail est terminé quand le
    # mode guidé retrouve ces bulletins, avec le même résultat que le formulaire complet".

    test "Contrôle final Test 1 — infirmier titulaire grade 1 échelon 5, bulletin de mai 2026" do
      result = PayslipCalculator.call(
        mois_paie: "2026-05", statut: "titulaire", profession: "ide", grade: "ide_grade1",
        echelon: 5, quotite: "1.0", departement_code: "75", nb_enfants_sft: 3, nbi_points: 0,
        dtc_montant: "20.62", ft9_actif: true, soins_critiques: true,
        heures_nuit: "2.31", heures_dimanche: "12", jw0_regul_heures: "12", hs_m2_dimanche: "12",
        taux_pas: "3.6"
      )

      assert_empty result.errors
      assert_in_delta 2417.08, line(result, "BT0")[:montant], 0.01
      assert_in_delta 72.51, line(result, "BR0")[:montant], 0.01
      assert_in_delta 208.61, line(result, "CS0")[:montant], 0.01
      assert_in_delta 20.62, line(result, "DTC")[:montant], 0.01
      assert_in_delta 190.00, line(result, "FT9")[:montant], 0.01
      assert_in_delta 118.00, line(result, "SCR")[:montant], 0.01
      assert_in_delta 413.40, line(result, "IT8")[:montant], 0.01
      assert_in_delta 9.48, line(result, "JMA")[:montant], 0.01
      assert_in_delta 180.00, line(result, "JW0")[:montant], 0.01
      assert_in_delta 4132.91, result.brut_total, 0.01
      assert_in_delta 3440.47, result.net_avant_pas, 0.01
      assert_in_delta 114.21, line(result, "Q60")[:montant], 0.01
    end

    test "Contrôle final Test 2 — primes de juin d'un IADE 2e grade passé à l'échelon 4" do
      result = PayslipCalculator.call(
        mois_paie: "2026-06", statut: "titulaire", profession: "iade", grade: "grade2",
        echelon: 4, quotite: "1.0", departement_code: "75", nb_enfants_sft: 0, nbi_points: 0,
        date_entree_echelon: "2026-04-01", jours_absence_psr: "1"
      )

      assert_empty result.errors
      assert_in_delta 564.24, line(result, "LSU")[:montant], 0.01
      assert_in_delta 1342.92, line(result, "PSR")[:montant], 0.01
      refute_includes line(result, "PSR")[:label], "estimation"
    end

    private

    def base_params
      {
        mois_paie: "2026-08",
        statut: "titulaire",
        profession: "iade",
        grade: "grade1",
        echelon: 5,
        quotite: "1.0",
        departement_code: "75",
        nb_enfants_sft: 0,
        nbi_points: 0
      }
    end

    def line(result, code)
      result.lines.find { |entry| entry[:code] == code }
    end

    def assert_line(result, code, type:)
      entry = line(result, code)
      assert entry, "Expected payslip line #{code} to be present"
      assert_equal type, entry[:type]
    end
  end
end
