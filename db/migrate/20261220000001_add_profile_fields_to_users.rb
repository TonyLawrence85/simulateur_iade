class AddProfileFieldsToUsers < ActiveRecord::Migration[8.1]
  def change
    add_column :users, :profession,          :string
    add_column :users, :date_entree_echelon, :date
    add_column :users, :profile_completed_at, :datetime
    add_column :users, :horaire_soir_debut,  :string
    add_column :users, :horaire_soir_fin,    :string
    add_column :users, :horaire_nuit_debut,  :string
    add_column :users, :horaire_nuit_fin,    :string
  end
end
