class AddPosteFieldsToUsers < ActiveRecord::Migration[8.1]
  def change
    add_column :users, :ft9_actif, :boolean, default: false
    add_column :users, :ft9_montant, :decimal, precision: 10, scale: 2
    add_column :users, :soins_critiques, :boolean, default: false
    add_column :users, :encadre_etudiants, :boolean, default: false
  end
end
