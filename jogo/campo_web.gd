class_name CampoWeb
extends Node
## Põe um <input> do navegador exatamente sobre um LineEdit. O canvas não recebe
## acentos compostos nem abre o teclado do celular; o <input> faz as duas coisas.

const JS := """
window.velorio = {
  campos: {},
  criar(id, valor, dica, max, foco, aoMudar, aoEnviar) {
    const c = document.createElement('input');
    Object.assign(c, { type: 'text', value: valor, placeholder: dica, maxLength: max, autocomplete: 'off', enterKeyHint: 'done' });
    c.setAttribute('aria-label', dica);
    c.style.cssText = 'position:fixed;box-sizing:border-box;margin:0;border:3px solid transparent;outline:none;background:#fbf1dc;color:#1d1216;font-family:Georgia,serif;font-weight:600;z-index:5';
    c.onfocus = () => c.style.borderColor = '#f5b82e';
    c.onblur = () => c.style.borderColor = 'transparent';
    c.oninput = () => aoMudar(c.value);
    c.onkeydown = (e) => { e.stopPropagation(); if (e.key === 'Enter' && !e.isComposing) aoEnviar(c.value); };
    document.body.appendChild(c);
    this.campos[id] = c;
    if (foco && !matchMedia('(pointer: coarse)').matches) c.focus();
  },
  mover(id, x, y, w, h, fonte) {
    const s = this.campos[id].style, k = document.querySelector('canvas');
    const r = k.getBoundingClientRect(), e = r.width / k.width;
    s.left = r.left + x * e + 'px'; s.top = r.top + y * e + 'px';
    s.width = w * e + 'px'; s.height = h * e + 'px';
    s.fontSize = Math.max(16, fonte * e) + 'px'; s.padding = '0 ' + 9 * e + 'px'; s.borderRadius = 8 * e + 'px';
  },
  tirar(id) { this.campos[id]?.remove(); delete this.campos[id]; },
  digitando() { return document.activeElement?.tagName === 'INPUT'; }
};
"""

static var _ponte: JavaScriptObject
static var _contador := 0

var campo: LineEdit
var foco := false
var _id := ""
var _ultimo := Rect2()
var _ao_mudar: JavaScriptObject
var _ao_enviar: JavaScriptObject


static func ponte() -> JavaScriptObject:
	if _ponte == null:
		JavaScriptBridge.eval(JS, true)
		_ponte = JavaScriptBridge.get_interface("velorio")
	return _ponte


func _ready() -> void:
	campo = get_parent()
	_contador += 1
	_id = "c%d" % _contador
	_ao_mudar = JavaScriptBridge.create_callback(func(a: Array) -> void:
		campo.text = str(a[0])
		campo.text_changed.emit(campo.text))
	_ao_enviar = JavaScriptBridge.create_callback(func(a: Array) -> void:
		campo.text_submitted.emit(str(a[0])))
	ponte().criar(_id, campo.text, campo.placeholder_text, campo.max_length, foco, _ao_mudar, _ao_enviar)


func _process(_d: float) -> void:
	# Coordenadas lógicas do Godot -> pixels do canvas.
	var escala := Vector2(get_window().size) / get_viewport().get_visible_rect().size
	var g := campo.get_global_rect()
	var r := Rect2(g.position * escala, g.size * escala)
	if r != _ultimo:
		_ultimo = r
		ponte().mover(_id, r.position.x, r.position.y, r.size.x, r.size.y, 18.0 * escala.x)


func _exit_tree() -> void:
	ponte().tirar(_id)
