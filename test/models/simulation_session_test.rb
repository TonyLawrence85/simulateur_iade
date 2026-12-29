require "test_helper"

class SimulationSessionTest < ActiveSupport::TestCase
  def build_session(mois_paie:)
    user = User.create!(email: "simulation_session_test@example.com", password: "password123")
    user.simulation_sessions.build(
      mois_paie: mois_paie, profession: "iade", statut: "titulaire", grade: "grade1",
      echelon: 1, quotite: 1.0, departement_code: "75", confirm_decalage: true
    )
  end

  test "refuse un mois de paie dans le futur" do
    futur = (Date.current + 2.months).strftime("%Y-%m")
    session = build_session(mois_paie: futur)

    assert_not session.valid?
    assert_includes session.errors[:mois_paie].join, "n'existe pas encore"
  end

  test "accepte le mois en cours" do
    session = build_session(mois_paie: Date.current.strftime("%Y-%m"))

    assert session.valid?
  end

  test "accepte un mois passé" do
    session = build_session(mois_paie: (Date.current - 2.months).strftime("%Y-%m"))

    assert session.valid?
  end
end
