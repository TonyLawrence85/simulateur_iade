class AddNspFieldsToSimulationSessions < ActiveRecord::Migration[8.1]
  def change
    add_column :simulation_sessions, :nsp_fields, :text
  end
end
