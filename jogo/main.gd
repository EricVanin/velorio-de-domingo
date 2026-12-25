extends Control
## Cliente do Velório de Domingo. O servidor manda o estado; aqui só se desenha.

const FUNDO := Color("0e332a")
const FUNDO_CLARO := Color("1b4a3d")
const TINTA := Color("1d1216")
const PAPEL := Color("fbf1dc")
const CERVEJA := Color("f5b82e")
const BRASA := Color("c8352b")
const APAGADO := Color("a9c2b6")
const ARQUIVO := "user://cartas.json"
const MAX_TEXTO := 140
const FONTE_TITULO := preload("res://fontes/alfa.woff2")

var rede: Rede
var tela := "inicio"
var estado := {}
var selecao: Array[int] = []
var minhas := {"nome": "", "perguntas": [], "respostas": []}
var aba := "respostas"
var rascunho := ""
var codigo_digitado := ""
var conectado := false
var retrato := false
var _largura := 0.0

var palco: MarginContainer
var aviso: Label
var rolagem: ScrollContainer
var _aviso_ate := 0.0
var _pendente := false


func _ready() -> void:
	_carregar()
	var fundo := ColorRect.new()
	fundo.color = FUNDO
	fundo.set_anchors_preset(PRESET_FULL_RECT)
	add_child(fundo)
	palco = MarginContainer.new()
	palco.set_anchors_preset(PRESET_FULL_RECT)
	add_child(palco)
	aviso = Label.new()
	aviso.set_anchors_and_offsets_preset(PRESET_BOTTOM_WIDE)
	aviso.offset_top = -120
	aviso.offset_bottom = -76
	aviso.offset_left = 16
	aviso.offset_right = -16
	aviso.grow_vertical = GROW_DIRECTION_BEGIN
	aviso.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	aviso.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	aviso.add_theme_stylebox_override("normal", _caixa(BRASA, 8, 12))
	aviso.add_theme_color_override("font_color", PAPEL)
	aviso.mouse_filter = MOUSE_FILTER_IGNORE
	aviso.visible = false
	add_child(aviso)

	rede = Rede.new()
	rede.recebeu.connect(_ao_receber)
	rede.mudou.connect(_ao_mudar_conexao)
	if OS.has_feature("web"):
		codigo_digitado = str(JavaScriptBridge.eval("(new URLSearchParams(location.search).get('sala')||'').slice(0,4).toUpperCase()"))
		var salvo: Variant = JavaScriptBridge.eval("sessionStorage.getItem('velorio')||''")
		var r: Variant = JSON.parse_string(salvo) if salvo else null
		if r is Dictionary:
			rede.retomada = r
	add_child(rede)
	get_window().size_changed.connect(_ajustar)
	_ajustar()
	_desenhar()


func _process(_d: float) -> void:
	if aviso.visible and Time.get_ticks_msec() > _aviso_ate:
		aviso.visible = false


func _ajustar() -> void:
	var t := Vector2(get_window().size)
	# O teclado do celular encolhe a janela: não é motivo para virar o layout.
	if OS.has_feature("web") and _largura == t.x and CampoWeb.ponte().digitando():
		return
	_largura = t.x
	var novo := t.x < t.y
	get_window().content_scale_size = Vector2i(430, 760) if novo else Vector2i(1100, 680)
	if novo != retrato:
		retrato = novo
		_redesenhar()


# --- Rede ---------------------------------------------------------------

func _ao_mudar_conexao(ok: bool) -> void:
	conectado = ok
	if not ok:
		_avisar("Conexão caiu. Tentando voltar...")


func _ao_receber(m: Dictionary) -> void:
	match m.t:
		"entrou":
			rede.retomada = {"t": "voltar", "codigo": m.codigo, "token": m.token}
			_guardar_sessao(JSON.stringify(rede.retomada))
			_enviar_cartas()
			if tela == "inicio":
				tela = "sala"
		"expirou":
			_voltar_ao_inicio()
			_avisar("Aquela sala já foi enterrada.")
		"outra_aba":
			rede.retomada = {}
			estado = {}
			tela = "inicio"
			_avisar("O jogo foi aberto em outra aba. Recarrega para voltar.")
			_redesenhar()
		"erro":
			_avisar(m.msg)
		"estado":
			var antes: Dictionary = estado
			estado = m
			if antes.get("rodada") != m.rodada or antes.get("fase") != m.fase:
				selecao.clear()
			if tela == "editor":
				if m.fase == "lobby" or antes.get("fase") == m.fase:
					return
				_avisar("O jogo começou!")
			tela = "sala"
			_redesenhar()


func _voltar_ao_inicio() -> void:
	rede.retomada = {}
	_guardar_sessao("")
	estado = {}
	tela = "inicio"
	_redesenhar()


func _guardar_sessao(texto: String) -> void:
	if OS.has_feature("web"):
		JavaScriptBridge.eval("sessionStorage.setItem('velorio', %s)" % JSON.stringify(texto))


func _enviar_cartas() -> void:
	rede.enviar({"t": "cartas", "perguntas": minhas.perguntas, "respostas": minhas.respostas})


# --- Cartas próprias, guardadas no aparelho -------------------------------

func _carregar() -> void:
	if not FileAccess.file_exists(ARQUIVO):
		return
	var d: Variant = JSON.parse_string(FileAccess.get_file_as_string(ARQUIVO))
	if d is Dictionary:
		for k in minhas:
			if d.has(k) and typeof(d[k]) == typeof(minhas[k]):
				minhas[k] = d[k]


func _salvar() -> void:
	var f := FileAccess.open(ARQUIVO, FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify(minhas))
		f.close()


# --- Peças de interface ---------------------------------------------------

func _caixa(cor: Color, raio := 10, margem := 14, chanfro := false) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = cor
	s.set_corner_radius_all(raio)
	s.corner_detail = 1 if chanfro else 6
	s.set_content_margin_all(margem)
	return s


func _texto(t: String, tam := 17, cor := PAPEL, titulo := false) -> Label:
	var l := Label.new()
	l.text = t
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.add_theme_font_size_override("font_size", tam)
	l.add_theme_color_override("font_color", cor)
	if titulo:
		l.add_theme_font_override("font", FONTE_TITULO)
	return l


func _botao(t: String, acao: Callable, forte := true, ativo := true) -> Button:
	var b := Button.new()
	b.text = t
	b.disabled = not ativo
	b.custom_minimum_size.y = 50
	b.focus_mode = FOCUS_NONE
	b.add_theme_font_size_override("font_size", 18)
	var cor := CERVEJA if forte else FUNDO_CLARO
	var tinta := TINTA if forte else PAPEL
	for e in ["normal", "hover", "pressed", "disabled"]:
		var s := _caixa(cor, 8, 12)
		s.border_width_bottom = 4
		s.border_color = cor.darkened(0.35)
		if e == "hover":
			s.bg_color = cor.lightened(0.12)
		elif e == "pressed":
			s.border_width_bottom = 0
			s.border_width_top = 4
			s.border_color = FUNDO
		elif e == "disabled":
			s.bg_color = FUNDO_CLARO
			s.border_color = FUNDO_CLARO
		b.add_theme_stylebox_override(e, s)
	for c in ["font_color", "font_hover_color", "font_pressed_color"]:
		b.add_theme_color_override(c, tinta)
	b.add_theme_color_override("font_disabled_color", APAGADO)
	b.pressed.connect(acao)
	return b


func _campo(valor: String, dica: String, maximo: int, mudou: Callable, foco := false) -> LineEdit:
	var c := LineEdit.new()
	c.text = valor
	c.placeholder_text = dica
	c.max_length = maximo
	c.custom_minimum_size.y = 50
	c.add_theme_font_size_override("font_size", 18)
	c.add_theme_stylebox_override("normal", _caixa(PAPEL, 8, 12))
	c.add_theme_stylebox_override("read_only", _caixa(PAPEL, 8, 12))
	var borda := _caixa(Color.TRANSPARENT, 8, 12)
	borda.set_border_width_all(3)
	borda.border_color = CERVEJA
	c.add_theme_stylebox_override("focus", borda)
	for n in ["font_color", "font_uneditable_color", "caret_color"]:
		c.add_theme_color_override(n, TINTA)
	c.add_theme_color_override("font_placeholder_color", Color(TINTA, 0.55))
	c.text_changed.connect(mudou)
	if OS.has_feature("web"):
		c.editable = false
		c.mouse_filter = MOUSE_FILTER_IGNORE
		var w := CampoWeb.new()
		w.foco = foco
		c.add_child(w)
	elif foco:
		c.ready.connect(func() -> void:
			c.grab_focus()
			c.edit()
			c.caret_column = c.text.length())
	return c


func _coluna(sep := 12) -> VBoxContainer:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", sep)
	v.size_flags_horizontal = SIZE_EXPAND_FILL
	return v


func _linha(sep := 10) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", sep)
	h.size_flags_horizontal = SIZE_EXPAND_FILL
	return h


func _rolar(filho: Control) -> ScrollContainer:
	var s := ScrollContainer.new()
	s.size_flags_vertical = SIZE_EXPAND_FILL
	s.size_flags_horizontal = SIZE_EXPAND_FILL
	s.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	filho.size_flags_horizontal = SIZE_EXPAND_FILL
	s.add_child(filho)
	return s


## Carta de pergunta: preta, com os cantos cortados como tampa de caixão.
func _carta_pergunta(t: String, tam := 23) -> PanelContainer:
	var p := PanelContainer.new()
	var s := _caixa(TINTA, 24, 24, true)
	s.set_border_width_all(2)
	s.border_color = CERVEJA
	p.add_theme_stylebox_override("panel", s)
	p.size_flags_horizontal = SIZE_EXPAND_FILL
	var l := _texto(t.replace("____", "______"), tam)
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	p.add_child(l)
	return p


func _carta_resposta(t: String, marca := "", acesa := false, acao := Callable()) -> Button:
	var b := Button.new()
	b.text = t
	b.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.focus_mode = FOCUS_NONE
	b.clip_text = false
	b.custom_minimum_size = Vector2(0, 118)
	b.size_flags_horizontal = SIZE_EXPAND_FILL
	b.size_flags_vertical = SIZE_FILL
	b.add_theme_font_size_override("font_size", 14 if t.length() > 80 else 17)
	for e in ["normal", "hover", "pressed", "disabled"]:
		var s := _caixa(CERVEJA if acesa else PAPEL, 8, 14)
		if e == "hover" and not acesa:
			s.bg_color = Color.WHITE
		s.border_width_bottom = 5
		s.border_color = s.bg_color.darkened(0.25)
		b.add_theme_stylebox_override(e, s)
	for c in ["font_color", "font_hover_color", "font_pressed_color", "font_disabled_color"]:
		b.add_theme_color_override(c, TINTA)
	if acao.is_valid():
		b.pressed.connect(acao)
	else:
		b.disabled = true
	if marca != "":
		var n := _texto(marca, 20, BRASA, true)
		n.autowrap_mode = TextServer.AUTOWRAP_OFF
		n.set_anchors_and_offsets_preset(PRESET_BOTTOM_RIGHT)
		n.offset_left = -26
		n.offset_top = -36
		b.add_child(n)
	return b


func _avisar(t: String) -> void:
	aviso.text = t
	aviso.visible = true
	_aviso_ate = Time.get_ticks_msec() + 4000
	get_tree().create_timer(4.1).timeout.connect(func() -> void: pass)


# --- Telas ----------------------------------------------------------------

func _redesenhar() -> void:
	if not _pendente:
		_pendente = true
		_desenhar.call_deferred()


func _desenhar() -> void:
	_pendente = false
	var posicao := rolagem.scroll_vertical if is_instance_valid(rolagem) else 0
	rolagem = null
	for f in palco.get_children():
		palco.remove_child(f)
		f.queue_free()
	var raiz := _coluna(0)
	palco.add_child(raiz)
	raiz.add_child(Toalha.new())
	var m := MarginContainer.new()
	m.size_flags_vertical = SIZE_EXPAND_FILL
	for lado in ["left", "right", "top", "bottom"]:
		m.add_theme_constant_override("margin_" + lado, 16 if retrato else 24)
	raiz.add_child(m)
	match tela:
		"editor": _tela_editor(m)
		"sala":
			if estado.is_empty():
				m.add_child(_texto("Entrando na sala...", 22))
			elif estado.fase == "lobby":
				_tela_lobby(m)
			else:
				_tela_jogo(m)
		_: _tela_inicio(m)
	if is_instance_valid(rolagem) and posicao > 0:
		var alvo := rolagem
		await get_tree().process_frame
		if is_instance_valid(alvo):
			alvo.scroll_vertical = posicao


func _duas_colunas(m: Control) -> Array:
	var caixa: BoxContainer = VBoxContainer.new() if retrato else HBoxContainer.new()
	caixa.add_theme_constant_override("separation", 14 if retrato else 32)
	m.add_child(caixa)
	var a := _coluna(12)
	var b := _coluna(12)
	b.size_flags_vertical = SIZE_EXPAND_FILL
	if not retrato:
		a.size_flags_stretch_ratio = 0.55
	caixa.add_child(a)
	caixa.add_child(b)
	return [a, b]


func _total_minhas() -> int:
	return minhas.perguntas.size() + minhas.respostas.size()


func _tela_inicio(m: Control) -> void:
	var cols := _duas_colunas(m)
	var a: VBoxContainer = cols[0]
	var b: VBoxContainer = cols[1]
	if not retrato:
		a.size_flags_stretch_ratio = 1.0
		a.alignment = BoxContainer.ALIGNMENT_CENTER
		b.alignment = BoxContainer.ALIGNMENT_CENTER
	var nome_jogo := _texto("Velório\nde Domingo", 48 if retrato else 72, CERVEJA, true)
	nome_jogo.add_theme_constant_override("line_spacing", -14 if retrato else -24)
	a.add_child(nome_jogo)
	a.add_child(_texto("O morto já esfriou, a carne ainda não. Complete a frase da pior maneira possível.", 18))
	b.add_child(_campo(minhas.nome, "Teu nome", 16, func(t: String) -> void:
		minhas.nome = t
		_salvar()))
	b.add_child(_botao("Criar sala", func() -> void: _entrar("criar"), codigo_digitado == ""))
	b.add_child(_texto("Já tem sala? Digita o código:", 16, APAGADO))
	var l := _linha()
	var c := _campo(codigo_digitado, "Código", 4, func(t: String) -> void: codigo_digitado = t.to_upper())
	c.size_flags_horizontal = SIZE_EXPAND_FILL
	c.text_submitted.connect(func(_t: String) -> void: _entrar("entrar"))
	l.add_child(c)
	l.add_child(_botao("Entrar", func() -> void: _entrar("entrar"), codigo_digitado != ""))
	b.add_child(l)
	b.add_child(_botao("Minhas cartas (%d)" % _total_minhas(), _abrir_editor, false))


func _entrar(tipo: String) -> void:
	if str(minhas.nome).strip_edges() == "":
		_avisar("Escreve teu nome primeiro.")
		return
	if tipo == "entrar" and codigo_digitado.strip_edges().length() != 4:
		_avisar("O código tem 4 letras.")
		return
	rede.enviar({"t": tipo, "nome": minhas.nome, "codigo": codigo_digitado})
	if not conectado:
		_avisar("Conectando ao servidor...")


func _abrir_editor() -> void:
	tela = "editor"
	_redesenhar()


func _tela_lobby(m: Control) -> void:
	var dono: bool = estado.eu == estado.dono
	var cols := _duas_colunas(m)
	var a: VBoxContainer = cols[0]
	var b: VBoxContainer = cols[1]
	a.size_flags_stretch_ratio = 1.0
	a.add_child(_texto("Código da sala", 16, APAGADO))
	a.add_child(_texto(estado.codigo, 56 if retrato else 84, CERVEJA, true))
	a.add_child(_botao("Copiar convite", _copiar_convite, false))
	a.add_child(_botao("Minhas cartas (%d)" % _total_minhas(), _abrir_editor, false))
	a.add_child(_texto("Cartas de vocês no baralho. Perguntas: %d. Respostas: %d." % [estado.nossas.perguntas, estado.nossas.respostas], 15, APAGADO))

	b.add_child(_texto("Na mesa (%d)" % estado.jogadores.size(), 22, PAPEL, true))
	var lista := _coluna(6)
	for j in estado.jogadores:
		var nome: String = j.nome
		if j.id == estado.dono:
			nome += "  (criou a sala)"
		if not j.online:
			nome += "  (caiu)"
		lista.add_child(_texto(nome, 18, PAPEL if j.online else APAGADO))
	rolagem = _rolar(lista)
	b.add_child(rolagem)
	b.add_child(_opcoes("Pontos para vencer", [[3, "3"], [5, "5"], [7, "7"], [10, "10"]], int(estado.config.meta), "meta", dono))
	b.add_child(_opcoes("Baralho", [["misturado", "Do jogo + nossas"], ["nossas", "Só as nossas"]], estado.config.baralho, "baralho", dono))
	var falta: int = int(estado.minimo) - estado.jogadores.filter(func(j: Dictionary) -> bool: return j.online).size()
	var l := _linha()
	l.add_child(_botao("Sair", _sair, false))
	var texto := "Começar"
	if falta > 0:
		texto = "Falta %d pessoa" % falta if falta == 1 else "Faltam %d pessoas" % falta
	elif not dono:
		texto = "Esperando começar"
	var comecar := _botao(texto, func() -> void: rede.enviar({"t": "iniciar"}), true, dono and falta <= 0)
	comecar.size_flags_horizontal = SIZE_EXPAND_FILL
	l.add_child(comecar)
	b.add_child(l)


func _opcoes(titulo: String, itens: Array, atual: Variant, chave: String, ativo: bool) -> Control:
	var v := _coluna(4)
	v.add_child(_texto(titulo, 15, APAGADO))
	var l := _linha(8)
	for i in itens:
		var escolhido: bool = i[0] == atual
		var b := _botao(i[1], func() -> void: rede.enviar({"t": "config", chave: i[0]}), escolhido, ativo or escolhido)
		b.size_flags_horizontal = SIZE_EXPAND_FILL
		b.add_theme_font_size_override("font_size", 16)
		if not ativo:
			b.mouse_filter = MOUSE_FILTER_IGNORE
		l.add_child(b)
	v.add_child(l)
	return v


func _copiar_convite() -> void:
	var t: String = estado.codigo
	if OS.has_feature("web"):
		t = str(JavaScriptBridge.eval("location.origin+location.pathname")) + "?sala=" + t
	DisplayServer.clipboard_set(t)
	_avisar("Convite copiado. Manda no grupo.")


func _sair() -> void:
	rede.enviar({"t": "sair"})
	_voltar_ao_inicio()


func _nome(id: Variant) -> String:
	for j in estado.jogadores:
		if j.id == id:
			return j.nome
	return "alguém"


func _tela_jogo(m: Control) -> void:
	var fase: String = estado.fase
	var dono: bool = estado.eu == estado.dono
	var juiz: bool = estado.eu == estado.juiz
	var n := int(estado.lacunas)
	var ja_joguei := false
	for j in estado.jogadores:
		if j.id == estado.eu:
			ja_joguei = j.jogou
	var cols := _duas_colunas(m)
	var a: VBoxContainer = cols[0]
	var b: VBoxContainer = cols[1]

	var carta := _carta_pergunta(estado.pergunta, 20 if retrato else 25)
	if not retrato:
		carta.custom_minimum_size.y = 250
	a.add_child(carta)
	a.add_child(_placar())

	var titulo := ""
	match fase:
		"jogando":
			if juiz:
				titulo = "Tu é o juiz. Espera o pessoal jogar."
			elif ja_joguei:
				titulo = "Carta na mesa. Esperando os outros."
			else:
				titulo = "Escolhe tua carta" if n == 1 else "Escolhe %d cartas, na ordem" % n
		"julgando":
			titulo = "Escolhe a pior de todas" if juiz else "%s está julgando vocês" % _nome(estado.juiz)
		"resultado":
			titulo = "Ponto para %s" % _nome(estado.vencedor)
		"fim":
			titulo = "%s venceu o velório!" % _nome(estado.vencedor)
	b.add_child(_texto(titulo, 21 if retrato else 26, CERVEJA, true))

	var grade := GridContainer.new()
	grade.columns = 2 if retrato else 3
	grade.add_theme_constant_override("h_separation", 10)
	grade.add_theme_constant_override("v_separation", 10)
	if fase == "jogando":
		for c in estado.mao:
			var id := int(c.id)
			var pos := selecao.find(id)
			var pode := not juiz and not ja_joguei
			var k := _carta_resposta(c.texto, str(pos + 1) if pos >= 0 and n > 1 else "", pos >= 0, _marcar.bind(id) if pode else Callable())
			if not pode:
				k.modulate.a = 0.5
			grade.add_child(k)
	else:
		for i in estado.jogadas.size():
			var g: Dictionary = estado.jogadas[i]
			var v := _coluna(4)
			var venceu: bool = g.get("venceu", false)
			var acesa := venceu or (juiz and selecao.has(i))
			v.add_child(_carta_resposta("\n+ ".join(PackedStringArray(g.textos)), "", acesa, _marcar.bind(i) if juiz and fase == "julgando" else Callable()))
			if g.has("autor"):
				v.add_child(_texto(g.autor, 15, CERVEJA if venceu else APAGADO))
			grade.add_child(v)
	rolagem = _rolar(grade)
	b.add_child(rolagem)

	var l := _linha()
	l.add_child(_botao("Sair", _sair, false))
	if dono and fase in ["jogando", "julgando"]:
		l.add_child(_botao("Pular espera", func() -> void: rede.enviar({"t": "pular"}), false))
	var acao: Button
	if fase == "jogando" and not juiz and not ja_joguei:
		acao = _botao("Jogar", func() -> void: rede.enviar({"t": "jogar", "ids": selecao}), true, selecao.size() == n)
	elif fase == "julgando" and juiz:
		acao = _botao("Essa venceu", func() -> void: rede.enviar({"t": "escolher", "indice": selecao[0]}), true, selecao.size() == 1)
	elif fase == "resultado" and (juiz or dono):
		acao = _botao("Próxima rodada", func() -> void: rede.enviar({"t": "proxima"}))
	elif fase == "fim" and dono:
		acao = _botao("Jogar de novo", func() -> void: rede.enviar({"t": "denovo"}))
	if acao:
		acao.size_flags_horizontal = SIZE_EXPAND_FILL
		l.add_child(acao)
	b.add_child(l)


func _marcar(id: int) -> void:
	var limite := int(estado.lacunas) if estado.fase == "jogando" else 1
	if selecao.has(id):
		selecao.erase(id)
	else:
		if selecao.size() >= limite:
			selecao.pop_back()
		selecao.append(id)
	_redesenhar()


func _placar() -> Control:
	var f := HFlowContainer.new()
	f.add_theme_constant_override("h_separation", 8)
	f.add_theme_constant_override("v_separation", 6)
	for j in estado.jogadores:
		var e_juiz: bool = j.id == estado.juiz
		var t := "%s %d" % [j.nome, int(j.pontos)]
		if e_juiz:
			t += " · juiz"
		elif not j.online:
			t += " · caiu"
		elif j.jogou and estado.fase == "jogando":
			t += " · jogou"
		var l := _texto(t, 14, TINTA if e_juiz else (PAPEL if j.online else APAGADO))
		l.autowrap_mode = TextServer.AUTOWRAP_OFF
		l.add_theme_stylebox_override("normal", _caixa(CERVEJA if e_juiz else FUNDO_CLARO, 6, 7))
		f.add_child(l)
	return f


func _tela_editor(m: Control) -> void:
	var cols := _duas_colunas(m)
	var a: VBoxContainer = cols[0]
	var b: VBoxContainer = cols[1]
	a.size_flags_stretch_ratio = 0.9
	a.add_child(_texto("Minhas cartas", 30 if retrato else 40, CERVEJA, true))
	var abas := _linha(8)
	for k in ["respostas", "perguntas"]:
		var bt := _botao("%s (%d)" % [k.capitalize(), minhas[k].size()], func() -> void:
			aba = k
			_redesenhar(), aba == k)
		bt.size_flags_horizontal = SIZE_EXPAND_FILL
		abas.add_child(bt)
	a.add_child(abas)
	var perguntas := aba == "perguntas"
	var c := _campo(rascunho, "Escreve a pergunta" if perguntas else "Escreve a resposta", MAX_TEXTO, func(t: String) -> void: rascunho = t, true)
	c.text_submitted.connect(func(_t: String) -> void: _adicionar())
	a.add_child(c)
	var l := _linha(8)
	if perguntas:
		l.add_child(_botao("Pôr lacuna", func() -> void:
			rascunho = (rascunho.strip_edges() + " ____").strip_edges().left(MAX_TEXTO)
			_redesenhar(), false))
	var add := _botao("Adicionar", _adicionar)
	add.size_flags_horizontal = SIZE_EXPAND_FILL
	l.add_child(add)
	a.add_child(l)
	var ajuda := "Ficam guardadas neste aparelho e entram no baralho de toda sala em que tu jogar."
	if perguntas:
		ajuda = "A lacuna ____ é onde a resposta entra. Dá para usar até 3. Sem lacuna, vira uma pergunta normal."
	a.add_child(_texto(ajuda, 15, APAGADO))
	if not conectado and not OS.has_feature("web"):
		a.add_child(_texto("Sem conexão com o servidor.", 15, APAGADO))

	var lista := _coluna(8)
	if minhas[aba].is_empty():
		lista.add_child(_texto("Nenhuma ainda. Capricha na maldade.", 18, APAGADO))
	for i in range(minhas[aba].size() - 1, -1, -1):
		var texto: String = minhas[aba][i]
		var linha := _linha(8)
		var p := PanelContainer.new()
		p.size_flags_horizontal = SIZE_EXPAND_FILL
		p.add_theme_stylebox_override("panel", _caixa(TINTA if perguntas else PAPEL, 8, 12))
		p.add_child(_texto(texto, 16, PAPEL if perguntas else TINTA))
		linha.add_child(p)
		linha.add_child(_botao("Apagar", _apagar.bind(aba, texto), false))
		lista.add_child(linha)
	rolagem = _rolar(lista)
	b.add_child(rolagem)
	b.add_child(_botao("Pronto", func() -> void:
		tela = "inicio" if estado.is_empty() else "sala"
		_redesenhar()))


func _adicionar() -> void:
	var t := rascunho.strip_edges()
	if t == "":
		return
	if minhas[aba].has(t):
		_avisar("Essa carta já existe.")
		return
	if minhas[aba].size() >= 200:
		_avisar("Limite de 200 cartas de cada tipo.")
		return
	minhas[aba].append(t)
	rascunho = ""
	_cartas_mudaram()


func _apagar(qual: String, texto: String) -> void:
	minhas[qual].erase(texto)
	_cartas_mudaram()


func _cartas_mudaram() -> void:
	_salvar()
	if not estado.is_empty():
		_enviar_cartas()
	_redesenhar()
