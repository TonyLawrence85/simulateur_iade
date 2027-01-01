require "test_helper"

class SimulationsNewTest < ActionDispatch::IntegrationTest
  include Devise::Test::IntegrationHelpers

  test "le profil enregistré de l'agent (grade, profession) est repris dans le formulaire" do
    user = User.create!(
      email: "simulations_new_test@example.com", password: "password123456",
      profession: "ide", grade: "ide_grade1", echelon: 5, statut: "titulaire",
      quotite: 1.0, departement_code: "75", nb_enfants_sft: 0,
      profile_completed_at: 1.month.ago
    )
    sign_in user

    get new_simulation_path

    assert_response :success
    assert_select "select[name='simulation_session[grade]']" do
      assert_select "option[value='ide_grade1'][selected]", text: "Grade 1"
    end
  end
end
