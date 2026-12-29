class AddTransportFieldsToUsers < ActiveRecord::Migration[8.1]
  def change
    add_column :users, :wt1_a_abonnement, :string
    add_column :users, :wt1_zones,        :string
    add_column :users, :wt1_nuit_eligible, :string
    add_column :users, :type_navigo,      :string, default: "mensuel"
  end
end
