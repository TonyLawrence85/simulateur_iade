class AddNbNuitsAndSoinsCritiquesToSimulationSessions < ActiveRecord::Migration[8.1]
  def change
    add_column :simulation_sessions, :nb_nuits,        :integer
    add_column :simulation_sessions, :soins_critiques, :boolean, default: false
  end
end
