import { Controller } from "@hotwired/stimulus"
import { SIMULATION_CHAT_SCRIPT } from "controllers/simulation_chat_script"

// Mode guidé (chat à boutons) — Lot 2, étendu Lot 3 (synergie bulletin OCR) et retour en
// arrière. Ce contrôleur ne réimplémente AUCUNE règle métier : il pilote séquentiellement les
// mêmes champs réels du même <form> que le formulaire complet (steps 0-6, restés intacts mais
// masqués), en écrivant sur eux et en déclenchant les mêmes événements `input`/`change` déjà
// câblés dans simulation_controller.js — y compris pour le panneau d'estimation live (partagé,
// inchangé), l'upload de bulletin (`uploadBulletin`/`_applyExtraction`) et la soumission finale.
export default class extends Controller {
  static targets = ["messages", "composer", "progress"]

  connect() {
    this.answers = {}
    this.form = this.element.closest("form")
    this._askedCount = 0
    this._history = []       // { scriptIndex, answersSnapshotBefore } — un par question posée/sautée
    this._generation = 0     // invalide les promesses en attente après un retour en arrière
    this._pushBot(
      "Bonjour ! Je vais vous poser quelques questions simples pour estimer votre paie AP-HP. " +
      "Répondez en cliquant sur les boutons, ou en remplissant le champ proposé."
    )
    this._runIntroUpload()
  }

  // ── Intro : synergie bulletin OCR (Lot 3) ─────────────────────────
  async _runIntroUpload() {
    const fileInput = this.form.querySelector('[data-simulation-target="bulletinInput"]')
    if (!fileInput) { this._runScript(0); return }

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

    this._runScript(0)
  }

  // ── Boucle principale (reprenable à un index arbitraire) ──────────
  async _runScript(startIndex) {
    const gen = ++this._generation

    for (let i = startIndex; i < SIMULATION_CHAT_SCRIPT.length; i++) {
      const node = SIMULATION_CHAT_SCRIPT[i]
      if (node.when && !node.when(this.answers)) continue

      const snapshot = { ...this.answers }

      // Champ déjà renseigné par l'OCR du bulletin (classe posée par _setFv, zéro nouvelle
      // règle) : on ne pose pas la question, on l'affiche comme déjà répondue, modifiable via
      // le même ✏️ que n'importe quelle autre réponse.
      if (node.type !== "absences" && this._isPrefilled(node)) {
        const value = this._currentFieldValue(node.field)
        this.answers[node.id] = value
        this._pushBot(`${node.text} — lu automatiquement sur votre bulletin.`)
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
      else if (node.type === "confirm") value = await this._askConfirmNode(node)
      else value = await this._askFreeformNode(node)

      if (gen !== this._generation) return
      this.answers[node.id] = value
      this._tagLastBubbles(i, snapshot)
      this._history.push({ scriptIndex: i, answersSnapshotBefore: snapshot })
    }
    this._askLaunch()
  }

  _updateProgress() {
    this._askedCount++
    if (this.hasProgressTarget) this.progressTarget.textContent = `Question ${this._askedCount}`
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

  _labelForAnswer(node, value) {
    if (node.type === "choice") {
      const opt = this._choiceOptions(node).find(o => String(o.value) === String(value))
      return opt ? opt.label : String(value)
    }
    return value === "" || value === undefined ? "(laissé vide)" : String(value)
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
    if (node.options) return node.options.map(o => ({ value: o.value, label: o.label, el: null }))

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

  _askFreeform(text, hint, { type = "text", min, max, step, placeholder, optional = true } = {}) {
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
        this._pushUser(v === "" ? "(laissé vide)" : v)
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
        skip.textContent = "Passer"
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
    const i = await this._askChoice(node.text, node.hint, options)
    const opt = options[i]
    this._setAndFire(opt.el, opt.value)
    node.action?.(opt.value, { form: this.form })
    return opt.value
  }

  async _askConfirmNode(node) {
    await this._askConfirm(node.text, node.hint)
    // check_box Rails rend un input hidden ET la vraie case à cocher sous le même name="" —
    // on cible explicitement la case, pas le premier match générique (qui serait le hidden).
    const checkbox = this.form.querySelector(`input[type="checkbox"][name="${node.field}"]`)
    this._setAndFire(checkbox, true)
    return true
  }

  async _askFreeformNode(node) {
    const real = this._field(node.field)
    const value = await this._askFreeform(node.text, node.hint, {
      type: node.type,
      min: real?.min, max: real?.max, step: real?.step, placeholder: real?.placeholder,
      optional: !node.required
    })
    if (value !== "") this._setAndFire(real, value)
    return value
  }

  // ── Sous-flux répétable : absences (liste dynamique, cf. step 3) ──
  async _runAbsenceFlow() {
    const i = await this._askChoice(
      "Avez-vous eu une absence ce mois-ci (arrêt maladie, congé maternité, accident du travail, CLM/CLD...) ?",
      null,
      [{ value: "non", label: "Non" }, { value: "oui", label: "Oui" }]
    )
    if (i === 0) return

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
