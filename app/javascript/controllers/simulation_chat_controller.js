import { Controller } from "@hotwired/stimulus"
import { SIMULATION_CHAT_SCRIPT, moisEnClair, minutesDeNuit } from "controllers/simulation_chat_script"

// Mode guidé (chat à boutons) — Lot 2, étendu Lot 3 (synergie bulletin OCR) et retour en
// arrière, puis par la refonte "19 fiches" (profil agent persistant, événements du mois à
// cocher, « Je ne sais pas », PSR/LSU automatiques, nuit calculée depuis les horaires...). Ce
// contrôleur ne réimplémente AUCUNE règle métier : il pilote séquentiellement les mêmes champs
// réels du même <form> que le formulaire complet (steps 0-6, restés intacts mais masqués), en
// écrivant sur eux et en déclenchant les mêmes événements `input`/`change` déjà câblés dans
// simulation_controller.js — y compris pour le panneau d'estimation live (partagé, inchangé),
// l'upload de bulletin (`uploadBulletin`/`_applyExtraction`) et la soumission finale.
export default class extends Controller {
  static targets = ["messages", "composer", "progress"]
  static values = { profileCompleted: Boolean }

  connect() {
    this.answers = {}
    this.form = this.element.closest("form")
    this._askedCount = 0
    this._history = []       // { scriptIndex, answersSnapshotBefore } — un par question posée/sautée
    this._generation = 0     // invalide les promesses en attente après un retour en arrière
    this._nsp = []           // libellés des questions répondues "Je ne sais pas" (fiche 5)
    this._stopped = false    // vrai une fois basculé vers le formulaire complet (fiche 2/16)

    // confirm_decalage n'est plus posée en mode guidé (fiche 3) : la case, toujours requise par
    // le modèle, est cochée silencieusement dès le départ.
    this._setAndFire(
      this.form.querySelector('input[type="checkbox"][name="simulation_session[confirm_decalage]"]'),
      true
    )

    this._pushBot(
      "Bonjour ! Je vais vous poser quelques questions simples pour estimer votre paie AP-HP. " +
      "Répondez en cliquant sur les boutons, ou en remplissant le champ proposé."
    )
    this._runIntroUpload()
  }

  // ── Intro : synergie bulletin OCR (Lot 3) ─────────────────────────
  async _runIntroUpload() {
    const fileInput = this.form.querySelector('[data-simulation-target="bulletinInput"]')
    if (!fileInput) { this._runProfileIntro(); return }

    await new Promise(resolve => {
      this._pushBot(
        "Avant de commencer : si vous avez un bulletin de paie récent sous la main, vous pouvez " +
        "l'importer pour gagner du temps — je pré-remplirai mois, statut, grade, échelon, " +
        "quotité et profession automatiquement.",
      )
      this._clearComposer()

      const cleanup = () => {
        this.form.removeEventListener("simulation:bulletin-extracted", onExtracted)
        this.form.removeEventListener("simulation:bulletin-extract-failed", onFailed)
      }
      const finishSkip = () => {
        cleanup(); this._clearComposer(); this._pushUser("Je réponds aux questions"); resolve()
      }
      const onExtracted = () => {
        cleanup(); this._clearComposer(); this._pushUser("Bulletin importé"); resolve()
      }
      const onFailed = () => {
        cleanup(); this._clearComposer()
        this._pushUser("Bulletin importé")
        this._pushBot("Je n'ai pas réussi à lire ce bulletin automatiquement — pas de souci, je vous pose les questions normalement.")
        resolve()
      }

      const wrap = document.createElement("div")
      wrap.className = "chat-options"

      const importBtn = document.createElement("button")
      importBtn.type = "button"
      importBtn.className = "chat-option"
      importBtn.textContent = "📎 Importer mon bulletin"
      importBtn.addEventListener("click", () => fileInput.click())
      wrap.appendChild(importBtn)

      const skipBtn = document.createElement("button")
      skipBtn.type = "button"
      skipBtn.className = "chat-option"
      skipBtn.textContent = "Non, je réponds aux questions"
      skipBtn.addEventListener("click", finishSkip)
      wrap.appendChild(skipBtn)

      this.composerTarget.appendChild(wrap)
      this.form.addEventListener("simulation:bulletin-extracted", onExtracted)
      this.form.addEventListener("simulation:bulletin-extract-failed", onFailed)
    })

    this._runProfileIntro()
  }

  // ── Intro : profil agent déjà enregistré (fiche 1) ────────────────
  // Pour un agent qui a déjà terminé une simulation, tous les champs marqués `profile: true`
  // sont déjà remplis par défaut (User#simulation_defaults, mergé dans SimulationSession.new) :
  // on les saute silencieusement (aucune bulle par champ, contrairement à l'OCR) et on affiche
  // un seul message récapitulatif avec un lien pour tout rouvrir d'un coup.
  _runProfileIntro() {
    const firstMonthlyIndex = SIMULATION_CHAT_SCRIPT.findIndex(n => !n.profile)

    if (this.profileCompletedValue) {
      let skippedAny = false

      for (let i = 0; i < firstMonthlyIndex; i++) {
        const node = SIMULATION_CHAT_SCRIPT[i]
        if (node.when && !node.when(this.answers)) continue

        if (node.fieldsMap) {
          this.answers[node.id] = Object.entries(node.fieldsMap)
            .filter(([, fieldName]) => this._currentBooleanField(fieldName))
            .map(([value]) => value)
          skippedAny = true
          continue
        }

        if (!node.field || this._isPrefilled(node)) continue
        const el = this._field(node.field)
        if (!el) continue

        el.closest(".field-group")?.classList.add("field-profil")
        this.answers[node.id] = this._currentFieldValue(node.field)
        skippedAny = true
      }

      if (skippedAny) this._pushProfileRecap()
      this._runScript(firstMonthlyIndex)
      return
    }

    this._runScript(0)
  }

  _pushProfileRecap() {
    const bits = []
    const prof = this._choiceLabelFor("simulation_session[profession]", this.answers.profession)
    if (prof) bits.push(prof)
    const grade = this._choiceLabelFor("simulation_session[grade]", this.answers.grade)
    if (grade) bits.push(grade)
    if (this.answers.echelon) bits.push(`échelon ${this.answers.echelon}`)
    if (this.answers.quotite) bits.push(`${Math.round(Number(this.answers.quotite) * 100)}%`)
    if (this.answers.nb_enfants_sft) bits.push(`${this.answers.nb_enfants_sft} enfant(s)`)

    const cutStart = this.messagesTarget.children.length
    const bubble = this._pushBot(`Je reprends votre profil : ${bits.join(" · ")}.`)
    const link = document.createElement("button")
    link.type = "button"
    link.className = "chat-bubble__edit chat-bubble__edit--link"
    link.textContent = "Modifier mon profil"
    link.addEventListener("click", () => {
      this._generation++
      Array.from(this.messagesTarget.children).slice(cutStart).forEach(el => el.remove())
      this._clearComposer()
      this.answers = {}
      this.form.querySelectorAll(".field-profil").forEach(el => el.classList.remove("field-profil"))
      this._runScript(0)
    })
    bubble.appendChild(link)
  }

  // ── Boucle principale (reprenable à un index arbitraire) ──────────
  async _runScript(startIndex) { // rubocop-disable-ignore
    const gen = ++this._generation

    for (let i = startIndex; i < SIMULATION_CHAT_SCRIPT.length; i++) {
      // Fiche 9 : signale au panneau d'estimation live que la conversation connaît enfin le
      // métier, le grade et l'échelon (profil repris, bulletin importé ou questions répondues :
      // les trois chemins passent par `this.answers`, donc une seule vérification suffit ici).
      if (this.answers.profession && this.answers.grade && this.answers.echelon) {
        this.form.dataset.pret = "1"
      }

      const node = SIMULATION_CHAT_SCRIPT[i]
      if (node.when && !node.when(this.answers)) {
        if (node.id === "nbi_points") this._setAndFire(this._field(node.field), "15")
        continue
      }

      const snapshot = { ...this.answers }

      // Champ déjà renseigné par l'OCR du bulletin (classe posée par _setFv, zéro nouvelle
      // règle) : on ne pose pas la question, on l'affiche comme déjà répondue, modifiable via
      // le même ✏️ que n'importe quelle autre réponse.
      if (node.type !== "absences" && this._isPrefilled(node)) {
        const value = this._currentFieldValue(node.field)
        this.answers[node.id] = value
        this._pushBot(`${this._resolve(node.text)} — lu automatiquement sur votre bulletin.`)
        this._pushUser(this._labelForAnswer(node, value))
        this._tagLastBubbles(i, snapshot)
        this._history.push({ scriptIndex: i, answersSnapshotBefore: snapshot })
        continue
      }

      this._updateProgress()

      if (node.type === "absences") {
        const startCount = this.messagesTarget.children.length
        await this._runAbsenceFlow()
        if (gen !== this._generation) return
        Array.from(this.messagesTarget.children).slice(startCount).forEach(el => {
          el.dataset.scriptIndex = i
          if (el.classList.contains("chat-bubble--user")) this._addEditButton(el, i, snapshot)
        })
        this._history.push({ scriptIndex: i, answersSnapshotBefore: snapshot })
        continue
      }

      let value
      if (node.type === "choice") value = await this._askChoiceNode(node)
      else if (node.type === "multi") value = await this._askMultiNode(node)
      else if (node.type === "confirm") value = await this._askConfirmNode(node)
      else value = await this._askFreeformNode(node)

      if (gen !== this._generation) return
      this.answers[node.id] = value
      this._tagLastBubbles(i, snapshot)
      this._history.push({ scriptIndex: i, answersSnapshotBefore: snapshot })

      if (node.id === "ft1_semaines") this._setAndFire(this._field("simulation_session[ft1_mode]"), "semaines")

      // Changement d'échelon (fiche 1, point 7) : dès que mois_paie atteint la date estimée du
      // prochain échelon (_calcCarriere, déjà utilisée par le panneau carrière), on le signale.
      if (node.id === "mois_paie") this._checkEchelonChangeDue()
      if (node.id === "echelon_change_confirm" && value === "oui") this._applyEchelonChange()

      // IDE/AS avec horaires de profil connus : nb_soirs/nb_nuits sont convertis en heures de
      // nuit via minutesDeNuit() et écrits dans le vrai champ heures_nuit (fiche 19) — la suite
      // du calcul (add_jma côté serveur) ne change pas.
      if (node.id === "nb_soirs" || node.id === "nb_nuits") {
        const minutesSoir = minutesDeNuit(this.answers.horaire_soir_debut, this.answers.horaire_soir_fin)
        const minutesNuit = minutesDeNuit(this.answers.horaire_nuit_debut, this.answers.horaire_nuit_fin)
        const totalMinutes = (this.answers.nb_soirs || 0) * minutesSoir + (this.answers.nb_nuits || 0) * minutesNuit
        const heures = Math.round((totalMinutes / 60) * 100) / 100
        this._setAndFire(this._field("simulation_session[heures_nuit]"), heures)
      }

      // Bascule vers le formulaire complet (ex. "Passer au formulaire complet") : on arrête la
      // conversation là où elle en est, le chat redevient invisible (fiche 2, 16).
      if (this.form.querySelector('input[data-mode-radio]:checked')?.value === "expert") {
        this._stopped = true
        return
      }
    }
    this._askLaunch()
  }

  _updateProgress() {
    this._askedCount++
    if (this.hasProgressTarget) this.progressTarget.textContent = `Question ${this._askedCount}`
  }

  // ── Changement d'échelon (fiche 1, point 7) ───────────────────────
  // Réutilise _calcCarriere du contrôleur `simulation` (même carte carrière que le panneau
  // live) — aucun recalcul de date ou d'indice n'est dupliqué ici.
  _simulationController() {
    const el = this.element.closest('[data-controller~="simulation"]')
    return el && this.application.getControllerForElementAndIdentifier(el, "simulation")
  }

  _checkEchelonChangeDue() {
    this.answers._echelonChangeDue = false
    const sim = this._simulationController()
    const grade = this.answers.grade, echelon = parseInt(this.answers.echelon)
    const moisPaie = this.answers.mois_paie
    if (!sim || !grade || !echelon || !moisPaie) return

    const quotite = parseFloat(this.answers.quotite) || 1.0
    const dept = this.answers.departement_code || "75"
    const tauxIr = sim.IR_TAUX[sim.IR_ZONES[dept] || 3] || 0
    const c = sim._calcCarriere(grade, echelon, quotite, tauxIr, this.answers.date_entree_echelon)
    if (!c?.echelonSuivant || !c.dateEstimee) return

    const [annee, mois] = moisPaie.split("-").map(Number)
    const atteint = annee > c.dateEstimee.getFullYear() ||
      (annee === c.dateEstimee.getFullYear() && mois - 1 >= c.dateEstimee.getMonth())
    if (!atteint) return

    this.answers._echelonChangeDue = true
    this.answers._echelonSuivant = c.echelonSuivant
  }

  _applyEchelonChange() {
    this._setAndFire(this._field("simulation_session[echelon]"), String(this.answers._echelonSuivant))
    this._setAndFire(this._field("simulation_session[date_entree_echelon]"), "")
  }

  // ── Résolution de valeurs statiques ou fonctions de answers (fiche 3) ─
  _resolve(value) {
    return typeof value === "function" ? value(this.answers) : value
  }

  // ── Retour en arrière ─────────────────────────────────────────────
  _tagLastBubbles(scriptIndex, snapshotBefore) {
    const recent = Array.from(this.messagesTarget.children).slice(-2)
    recent.forEach(el => { el.dataset.scriptIndex = scriptIndex })
    const userBubble = recent[recent.length - 1]
    if (userBubble?.classList.contains("chat-bubble--user")) {
      this._addEditButton(userBubble, scriptIndex, snapshotBefore)
    }
  }

  _addEditButton(bubbleEl, scriptIndex, snapshotBefore) {
    const btn = document.createElement("button")
    btn.type = "button"
    btn.className = "chat-bubble__edit"
    btn.title = "Modifier cette réponse"
    btn.textContent = "✏️"
    btn.addEventListener("click", () => this._rewindTo(scriptIndex, snapshotBefore))
    bubbleEl.appendChild(btn)
  }

  _rewindTo(scriptIndex, snapshotBefore) {
    this._generation++ // invalide toute réponse en attente issue de l'itération précédente

    const children = Array.from(this.messagesTarget.children)
    const cutStart = children.findIndex(el => Number(el.dataset.scriptIndex) === scriptIndex)
    if (cutStart !== -1) children.slice(cutStart).forEach(el => el.remove())

    this._clearComposer()
    this.answers = { ...snapshotBefore }
    const histIdx = this._history.findIndex(h => h.scriptIndex === scriptIndex)
    if (histIdx !== -1) this._history = this._history.slice(0, histIdx)

    this._runScript(scriptIndex)
  }

  // ── Résolution des champs réels (aucune duplication de logique) ──
  _field(name) {
    return name ? this.form.querySelector(`[name="${name}"]`) : null
  }

  _radios(name) {
    return Array.from(this.form.querySelectorAll(`input[type="radio"][name="${name}"]`))
  }

  _isPrefilled(node) {
    if (!node.field) return false
    const el = this._field(node.field)
    return !!el?.closest(".field-group")?.classList.contains("field-prefilled")
  }

  _currentFieldValue(name) {
    const els = this.form.querySelectorAll(`[name="${name}"]`)
    if (!els.length) return undefined
    if (els.length > 1) {
      const checked = Array.from(els).find(el => el.checked)
      return (checked || els[0]).value
    }
    return els[0].type === "checkbox" ? els[0].checked : els[0].value
  }

  // Lit un champ booléen qu'il soit porté par une vraie case à cocher ou par une paire de
  // radios "0"/"1" (ex. ft9_actif) — utilisé par la reprise du profil (fieldsMap).
  _currentBooleanField(name) {
    const radios = this._radios(name)
    if (radios.length) {
      const checked = radios.find(r => r.checked)
      return !!checked && ["1", "true"].includes(checked.value)
    }
    const el = this._field(name)
    if (!el) return false
    return el.type === "checkbox" ? el.checked : ["1", "true"].includes(String(el.value))
  }

  // Écrit un champ booléen, radios ou case à cocher (fieldsMap de "concerne", fiche 6).
  _setBooleanField(name, bool) {
    const radios = this._radios(name)
    if (radios.length) {
      const target = radios.find(r => r.value === (bool ? "1" : "0"))
      this._setAndFire(target, true)
      return
    }
    this._setAndFire(this._field(name), bool)
  }

  _choiceLabelFor(fieldName, value) {
    if (value === undefined || value === null || value === "") return null
    const select = this._field(fieldName)
    if (select && select.tagName === "SELECT") {
      const opt = Array.from(select.querySelectorAll("option")).find(o => o.value === String(value))
      return opt ? opt.textContent.trim() : null
    }
    const radio = this._radios(fieldName).find(r => r.value === String(value))
    return radio ? radio.closest("label")?.textContent.trim() || null : null
  }

  _labelForAnswer(node, value) {
    if (node.type === "choice") {
      const opt = this._choiceOptions(node).find(o => String(o.value) === String(value))
      return opt ? opt.label : String(value)
    }
    if (value === "" || value === undefined) return "(laissé vide)"
    return node.type === "month" ? moisEnClair(value) : String(value)
  }

  _setAndFire(el, value) {
    if (!el) return
    if (el.type === "checkbox") el.checked = !!value
    else if (el.type === "radio") el.checked = true
    else el.value = value
    el.dispatchEvent(new Event("input", { bubbles: true }))
    el.dispatchEvent(new Event("change", { bubbles: true }))
  }

  _choiceOptions(node) {
    const resolvedOptions = this._resolve(node.options)
    if (resolvedOptions) return resolvedOptions.map(o => ({ value: o.value, label: o.label, el: null }))

    const select = this._field(node.field)
    if (select && select.tagName === "SELECT") {
      return Array.from(select.querySelectorAll("option"))
        .filter(o => o.value !== "")
        .map(o => ({ value: o.value, label: o.textContent.trim(), el: select }))
    }

    return this._radios(node.field).map(r => ({
      value: r.value, label: r.closest("label")?.textContent.trim() || r.value, el: r
    }))
  }

  // ── Rendu des bulles ──────────────────────────────────────────────
  _pushBot(text, hint) {
    const bubble = document.createElement("div")
    bubble.className = "chat-bubble chat-bubble--bot"
    bubble.innerHTML = `<p>${this._esc(text)}</p>${hint ? `<p class="chat-bubble__hint">${this._esc(hint)}</p>` : ""}`
    this.messagesTarget.appendChild(bubble)
    this._scrollToBottom()
    return bubble
  }

  _pushUser(text) {
    const bubble = document.createElement("div")
    bubble.className = "chat-bubble chat-bubble--user"
    bubble.textContent = text
    this.messagesTarget.appendChild(bubble)
    this._scrollToBottom()
    return bubble
  }

  _esc(s) {
    const div = document.createElement("div")
    div.textContent = String(s)
    return div.innerHTML
  }

  _scrollToBottom() {
    this.messagesTarget.scrollTop = this.messagesTarget.scrollHeight
  }

  _clearComposer() {
    this.composerTarget.innerHTML = ""
  }

  // ── Primitives de question (réutilisées par la boucle ET le sous-flux absences) ──
  _askChoice(text, hint, options) {
    return new Promise(resolve => {
      this._pushBot(text, hint)
      this._clearComposer()
      const wrap = document.createElement("div")
      wrap.className = "chat-options"
      options.forEach((opt, i) => {
        const btn = document.createElement("button")
        btn.type = "button"
        btn.className = "chat-option"
        btn.textContent = opt.label
        btn.addEventListener("click", () => {
          this._clearComposer()
          this._pushUser(opt.label)
          resolve(i)
        })
        wrap.appendChild(btn)
      })
      this.composerTarget.appendChild(wrap)
    })
  }

  _askFreeform(text, hint, { type = "text", min, max, step, placeholder, optional = true, nsp = false, formatEcho } = {}) {
    return new Promise(resolve => {
      this._pushBot(text, hint)
      this._clearComposer()
      const row = document.createElement("div")
      row.className = "chat-input-row"

      const input = document.createElement("input")
      input.type = type
      if (min !== undefined && min !== "") input.min = min
      if (max !== undefined && max !== "") input.max = max
      if (step !== undefined && step !== "") input.step = step
      if (placeholder) input.placeholder = placeholder
      input.className = "chat-input"
      row.appendChild(input)

      const send = document.createElement("button")
      send.type = "button"
      send.className = "btn btn--primary chat-send"
      send.textContent = "Valider"
      const submit = () => {
        const v = input.value
        this._clearComposer()
        this._pushUser(v === "" ? "(laissé vide)" : (formatEcho ? formatEcho(v) : v))
        resolve(v)
      }
      send.addEventListener("click", submit)
      input.addEventListener("keydown", e => { if (e.key === "Enter") { e.preventDefault(); submit() } })
      row.appendChild(send)
      this.composerTarget.appendChild(row)

      if (optional) {
        const skip = document.createElement("button")
        skip.type = "button"
        skip.className = "chat-skip"
        skip.textContent = nsp ? "Je ne sais pas" : "Passer"
        skip.addEventListener("click", () => {
          this._clearComposer()
          this._pushUser("(laissé vide)")
          resolve("")
        })
        this.composerTarget.appendChild(skip)
      }

      input.focus()
    })
  }

  _askConfirm(text, hint) {
    return new Promise(resolve => {
      this._pushBot(text, hint)
      this._clearComposer()
      const btn = document.createElement("button")
      btn.type = "button"
      btn.className = "btn btn--primary"
      btn.textContent = "Je confirme"
      btn.addEventListener("click", () => {
        this._clearComposer()
        this._pushUser("Je confirme")
        resolve(true)
      })
      this.composerTarget.appendChild(btn)
    })
  }

  // ── Application des nœuds déclaratifs ─────────────────────────────
  async _askChoiceNode(node) {
    const options = this._choiceOptions(node)
    if (node.nsp) options.push({ value: "nsp", label: "Je ne sais pas", el: null })

    for (;;) {
      const i = await this._askChoice(this._resolve(node.text), this._resolve(node.hint), options)
      const opt = options[i]

      if (opt.value === "nsp") {
        // Grade/échelon : le calcul est impossible sans eux (fiche 5) — on aide, puis on repose
        // la question au lieu d'avancer avec une valeur inconnue.
        if (node.blocking) {
          this._pushBot(node.blockingHint)
          continue
        }
        this._nsp.push(this._resolve(node.nspLabel || node.text))
        this._setAndFire(this._field("nsp_fields"), this._nsp.join(" | "))
        node.action?.(opt.value, { form: this.form })
        return "nsp"
      }

      this._setAndFire(opt.el, opt.value)
      node.action?.(opt.value, { form: this.form })
      return opt.value
    }
  }

  // Case à cocher multiple (fiche 2, fiche 6) : "rien" est exclusif des autres options ; au
  // moins une réponse est requise avant de pouvoir valider.
  async _askMultiNode(node) {
    const options = this._resolve(node.options) || []

    return new Promise(resolve => {
      this._pushBot(this._resolve(node.text), this._resolve(node.hint))
      this._clearComposer()

      const wrap = document.createElement("div")
      wrap.className = "chat-options chat-options--multi"
      const checkboxes = []
      const refreshSendState = () => { send.disabled = !checkboxes.some(cb => cb.checked) }

      options.forEach(opt => {
        const label = document.createElement("label")
        label.className = "chat-checkbox"
        const cb = document.createElement("input")
        cb.type = "checkbox"
        cb.value = opt.value
        cb.addEventListener("change", () => {
          if (opt.value === "rien" && cb.checked) {
            checkboxes.forEach(other => { if (other !== cb) other.checked = false })
          } else if (cb.checked) {
            const noneBox = checkboxes.find(o => o.value === "rien")
            if (noneBox) noneBox.checked = false
          }
          refreshSendState()
        })
        checkboxes.push(cb)
        label.appendChild(cb)
        label.appendChild(document.createTextNode(opt.label))
        wrap.appendChild(label)
      })
      this.composerTarget.appendChild(wrap)

      const send = document.createElement("button")
      send.type = "button"
      send.className = "btn btn--primary chat-send"
      send.textContent = "Valider"
      send.disabled = true
      send.addEventListener("click", () => {
        const values = checkboxes.filter(cb => cb.checked).map(cb => cb.value)
        this._clearComposer()
        this._pushUser(options.filter(o => values.includes(o.value)).map(o => o.label).join(", "))
        if (node.fieldsMap) {
          Object.entries(node.fieldsMap).forEach(([value, fieldName]) => {
            this._setBooleanField(fieldName, values.includes(value))
          })
        }
        resolve(values)
      })
      this.composerTarget.appendChild(send)
    })
  }

  async _askConfirmNode(node) {
    await this._askConfirm(this._resolve(node.text), this._resolve(node.hint))
    // check_box Rails rend un input hidden ET la vraie case à cocher sous le même name="" —
    // on cible explicitement la case, pas le premier match générique (qui serait le hidden).
    const checkbox = this.form.querySelector(`input[type="checkbox"][name="${node.field}"]`)
    this._setAndFire(checkbox, true)
    return true
  }

  async _askFreeformNode(node) {
    const real = this._field(node.field)
    const value = await this._askFreeform(this._resolve(node.text), this._resolve(node.hint), {
      type: node.type,
      min: real?.min, max: real?.max, step: real?.step, placeholder: real?.placeholder,
      optional: !node.required, nsp: node.nsp,
      // Fiche 3 : la bulle de l'agent répète sa réponse en clair ("décembre 2026"), jamais "2026-12".
      formatEcho: node.type === "month" ? (v => moisEnClair(v)) : undefined
    })
    if (value !== "") {
      this._setAndFire(real, value)
    } else if (node.nsp) {
      // Fiche 5 : une heure non chiffrée est calculée sans elle, et listée sous le résultat.
      this._nsp.push(this._resolve(node.nspLabel || node.text))
      this._setAndFire(this._field("nsp_fields"), this._nsp.join(" | "))
    }
    return value
  }

  // ── Sous-flux répétable : absences (liste dynamique, cf. step 3) ──
  // Fiche 2 : n'est atteint que si "absence" a été coché dans la question "evenements" — la
  // question Oui/Non d'origine a donc disparu d'ici (déjà répondue par la case cochée).
  async _runAbsenceFlow() {
    let again = true
    while (again) {
      const addBtn = this.form.querySelector('[data-action*="simulation#addAbsence"]')
      addBtn?.click()
      const cards = this.form.querySelectorAll('[data-simulation-target~="absenceCard"]')
      const card = cards[cards.length - 1]
      if (!card) break
      await this._askAbsenceCard(card)

      const again_i = await this._askChoice("Une autre absence à déclarer ce mois-ci ?", null,
        [{ value: "non", label: "Non" }, { value: "oui", label: "Oui" }])
      again = again_i === 1
    }
  }

  async _askAbsenceCard(card) {
    const typeSelect = card.querySelector(".absence-field--type")
    if (typeSelect) {
      const options = Array.from(typeSelect.querySelectorAll("option")).filter(o => o.value !== "")
        .map(o => ({ value: o.value, label: o.textContent.trim() }))
      const i = await this._askChoice("Quel type d'absence ?", null, options)
      this._setAndFire(typeSelect, options[i].value)
    }

    const debut = card.querySelector(".absence-field--debut")
    if (debut) {
      const v = await this._askFreeform("Date de début de l'arrêt ?", null, { type: "date", optional: false })
      this._setAndFire(debut, v)
    }

    const fin = card.querySelector(".absence-field--fin")
    if (fin) {
      const v = await this._askFreeform("Date de fin de l'arrêt (ou date prévue) ?", null, { type: "date", optional: false })
      this._setAndFire(fin, v)
    }

    // _syncAbsenceCard a déjà tourné (déclenché par le `change` de typeSelect ci-dessus) : les
    // blocs absence-q3/q4/q5/q6 pertinents sont déjà révélés, les autres restent display:none.
    for (const cls of ["absence-q3", "absence-q4", "absence-q5", "absence-q6"]) {
      const block = card.querySelector(`.${cls}`)
      if (!block || block.style.display === "none") continue
      const select = block.querySelector("select")
      if (!select) continue
      const label = block.querySelector(".field-label")?.textContent.trim() || "Précision sur cette absence"
      const hint = block.querySelector(".field-hint")?.textContent.trim()
      const options = Array.from(select.querySelectorAll("option")).filter(o => o.value !== "")
        .map(o => ({ value: o.value, label: o.textContent.trim() }))
      const i = await this._askChoice(label, hint, options)
      this._setAndFire(select, options[i].value)
    }
  }

  // ── Fin du script : lancement de la simulation (même submit que le formulaire complet) ──
  _askLaunch() {
    if (this._nsp.length) {
      this._pushBot(
        "Avant de lancer le calcul : pensez à vérifier ces points sur votre bulletin — " +
        this._nsp.join(" ; ") + "."
      )
    }
    this._pushBot("Merci ! J'ai tout ce qu'il me faut pour estimer votre paie — vous pouvez vérifier l'estimation dans le panneau à droite avant de lancer le calcul définitif.")
    this._clearComposer()
    const btn = document.createElement("button")
    btn.type = "button"
    btn.className = "btn btn--success btn--lg"
    btn.textContent = "Lancer la simulation →"
    btn.addEventListener("click", () => this.form.requestSubmit())
    this.composerTarget.appendChild(btn)
  }
}
