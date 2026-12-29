# This file is auto-generated from the current state of the database. Instead
# of editing this file, please use the migrations feature of Active Record to
# incrementally modify your database, and then regenerate this schema definition.
#
# This file is the source Rails uses to define your schema when running `bin/rails
# db:schema:load`. When creating a new database, `bin/rails db:schema:load` tends to
# be faster and is potentially less error prone than running all of your
# migrations from scratch. Old migrations may fail to apply correctly if those
# migrations use external dependencies or application code.
#
# It's strongly recommended that you check this file into your version control system.

ActiveRecord::Schema[8.1].define(version: 2026_12_29_000001) do
  # These are extensions that must be enabled in order to support this database
  enable_extension "pg_catalog.plpgsql"

  create_table "active_storage_attachments", force: :cascade do |t|
    t.bigint "blob_id", null: false
    t.datetime "created_at", null: false
    t.string "name", null: false
    t.bigint "record_id", null: false
    t.string "record_type", null: false
    t.index ["blob_id"], name: "index_active_storage_attachments_on_blob_id"
    t.index ["record_type", "record_id", "name", "blob_id"], name: "index_active_storage_attachments_uniqueness", unique: true
  end

  create_table "active_storage_blobs", force: :cascade do |t|
    t.bigint "byte_size", null: false
    t.string "checksum"
    t.string "content_type"
    t.datetime "created_at", null: false
    t.string "filename", null: false
    t.string "key", null: false
    t.text "metadata"
    t.string "service_name", null: false
    t.index ["key"], name: "index_active_storage_blobs_on_key", unique: true
  end

  create_table "active_storage_variant_records", force: :cascade do |t|
    t.bigint "blob_id", null: false
    t.string "variation_digest", null: false
    t.index ["blob_id", "variation_digest"], name: "index_active_storage_variant_records_uniqueness", unique: true
  end

  create_table "carriere_simulations", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.jsonb "inputs", default: {}, null: false
    t.string "kind", null: false
    t.jsonb "result"
    t.string "token", null: false
    t.datetime "updated_at", null: false
    t.bigint "user_id", null: false
    t.index ["token"], name: "index_carriere_simulations_on_token", unique: true
    t.index ["user_id", "kind"], name: "index_carriere_simulations_on_user_id_and_kind"
    t.index ["user_id"], name: "index_carriere_simulations_on_user_id"
  end

  create_table "department_zones", force: :cascade do |t|
    t.string "code"
    t.datetime "created_at", null: false
    t.date "date_debut"
    t.date "date_fin"
    t.string "nom"
    t.datetime "updated_at", null: false
    t.integer "zone"
  end

  create_table "grade_scales", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.date "date_debut"
    t.date "date_fin"
    t.integer "echelon"
    t.string "grade"
    t.integer "indice_majore"
    t.string "source"
    t.datetime "updated_at", null: false
  end

  create_table "point_values", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.date "date_debut"
    t.date "date_fin"
    t.text "notes"
    t.string "reference_decret"
    t.datetime "updated_at", null: false
    t.decimal "valeur"
  end

  create_table "simulation_sessions", force: :cascade do |t|
    t.jsonb "absences", default: [], null: false
    t.string "bulletin_file_path"
    t.boolean "confirm_decalage"
    t.datetime "created_at", null: false
    t.decimal "cumul_hs_brut_anterieur"
    t.date "date_entree_echelon"
    t.string "departement_code"
    t.decimal "dtc_montant"
    t.integer "echelon"
    t.integer "fmd_jours_annee"
    t.string "fmd_mode"
    t.string "ft1_mode"
    t.decimal "ft1_montant", precision: 10, scale: 2
    t.integer "ft1_semaines"
    t.boolean "ft9_actif", default: false
    t.decimal "ft9_montant", precision: 10, scale: 2
    t.boolean "garde_alternee"
    t.string "grade"
    t.string "heure_debut_service"
    t.string "heure_fin_service"
    t.decimal "heures_dimanche"
    t.decimal "heures_ferie"
    t.decimal "heures_nuit"
    t.decimal "heures_par_garde", precision: 4, scale: 1
    t.decimal "heures_weekend_garde"
    t.decimal "hs_m2_dimanche"
    t.decimal "hs_m2_ferie"
    t.decimal "hs_m2_jour"
    t.decimal "hs_m2_nuit"
    t.decimal "iss_montant"
    t.integer "jours_absence_psr", default: 0
    t.integer "jours_anr", default: 0
    t.integer "jours_carence", default: 0
    t.integer "jours_clm_cld_demi", default: 0
    t.integer "jours_clm_cld_plein", default: 0
    t.integer "jours_cmo50", default: 0
    t.integer "jours_cmo90", default: 0
    t.decimal "jw0_regul_heures"
    t.string "mois_paie"
    t.decimal "montant_lsu", precision: 10, scale: 2
    t.decimal "montant_primes_diverses", precision: 10, scale: 2
    t.decimal "montant_psr", precision: 10, scale: 2
    t.decimal "mutuelle"
    t.decimal "navigo_montant_annuel", precision: 8, scale: 2
    t.integer "nb_apres_midi"
    t.integer "nb_enfants_sft"
    t.decimal "nb_gardes", precision: 6, scale: 2
    t.integer "nb_matins"
    t.integer "nb_nuits"
    t.integer "nb_soirs"
    t.integer "nbi_points"
    t.text "nsp_fields"
    t.string "profession", default: "iade", null: false
    t.decimal "quotite"
    t.decimal "real_brut_total"
    t.jsonb "real_lines"
    t.decimal "real_net_paye"
    t.decimal "result_brut_total"
    t.decimal "result_cotisations_total"
    t.jsonb "result_lines"
    t.decimal "result_net_avant_pas"
    t.decimal "result_net_paye"
    t.integer "self_nb_repas"
    t.string "self_repas_eligible"
    t.boolean "simulate_fmd", default: false
    t.boolean "soins_critiques", default: false
    t.string "statut"
    t.decimal "taux_pas"
    t.string "token"
    t.decimal "tp7_heures"
    t.decimal "tp8_heures"
    t.string "type_cycle"
    t.string "type_navigo", default: "mensuel"
    t.datetime "updated_at", null: false
    t.bigint "user_id", null: false
    t.string "wt1_a_abonnement"
    t.decimal "wt1_montant"
    t.string "wt1_nuit_eligible"
    t.string "wt1_zones"
    t.string "xrn_eligible"
    t.integer "xrn_nb_nuits"
    t.index ["user_id"], name: "index_simulation_sessions_on_user_id"
  end

  create_table "users", force: :cascade do |t|
    t.boolean "admin", default: false, null: false
    t.datetime "created_at", null: false
    t.date "date_entree_echelon"
    t.string "departement_code"
    t.decimal "dtc_montant"
    t.integer "echelon"
    t.string "email", default: "", null: false
    t.boolean "encadre_etudiants", default: false
    t.string "encrypted_password", default: "", null: false
    t.boolean "ft9_actif", default: false
    t.decimal "ft9_montant", precision: 10, scale: 2
    t.boolean "garde_alternee"
    t.string "grade"
    t.string "horaire_nuit_debut"
    t.string "horaire_nuit_fin"
    t.string "horaire_soir_debut"
    t.string "horaire_soir_fin"
    t.decimal "iss_montant"
    t.decimal "mutuelle"
    t.integer "nb_enfants_sft"
    t.integer "nbi_points"
    t.string "profession"
    t.datetime "profile_completed_at"
    t.decimal "quotite"
    t.datetime "remember_created_at"
    t.datetime "reset_password_sent_at"
    t.string "reset_password_token"
    t.boolean "soins_critiques", default: false
    t.string "statut"
    t.decimal "taux_pas"
    t.string "type_cycle"
    t.string "type_navigo", default: "mensuel"
    t.datetime "updated_at", null: false
    t.string "wt1_a_abonnement"
    t.decimal "wt1_montant"
    t.string "wt1_nuit_eligible"
    t.string "wt1_zones"
    t.index ["email"], name: "index_users_on_email", unique: true
    t.index ["reset_password_token"], name: "index_users_on_reset_password_token", unique: true
  end

  add_foreign_key "active_storage_attachments", "active_storage_blobs", column: "blob_id"
  add_foreign_key "active_storage_variant_records", "active_storage_blobs", column: "blob_id"
  add_foreign_key "carriere_simulations", "users"
  add_foreign_key "simulation_sessions", "users"
end
