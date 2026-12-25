import http from 'node:http';
import fs from 'node:fs';
import path from 'node:path';
import zlib from 'node:zlib';
import { createHash, randomInt } from 'node:crypto';
import { fileURLToPath } from 'node:url';
import { WebSocketServer } from 'ws';
import { Sala, ErroDeJogo } from './jogo.js';

const AQUI = path.dirname(fileURLToPath(import.meta.url));
const baralho = JSON.parse(fs.readFileSync(path.join(AQUI, 'baralho.json'), 'utf8'));
const TIPOS = { '.html': 'text/html; charset=utf-8', '.js': 'text/javascript', '.wasm': 'application/wasm', '.png': 'image/png', '.svg': 'image/svg+xml' };
const LETRAS = 'ABCDEFGHJKLMNPQRSTUVWXYZ';
const MAX_SALAS = 300;

// Os arquivos ficam em memória, já comprimidos: o wasm cai de ~32 MB para menos de 10.
function carregarArquivos(pasta) {
  const mapa = new Map();
  if (!fs.existsSync(pasta)) return mapa;
  for (const nome of fs.readdirSync(pasta)) {
    const ext = path.extname(nome);
    if (nome.endsWith('.import') || !fs.statSync(path.join(pasta, nome)).isFile()) continue;
    const corpo = fs.readFileSync(path.join(pasta, nome));
    mapa.set('/' + nome, {
      corpo,
      gzip: ext === '.png' ? null : zlib.gzipSync(corpo, { level: 6 }),
      tipo: TIPOS[ext] ?? 'application/octet-stream',
      etag: `"${createHash('sha256').update(corpo).digest('hex').slice(0, 20)}"`,
    });
  }
  return mapa;
}

export function criarServidor({ tolerancia = 30_000, pausaResultado = 12_000, vidaSalaVazia = 300_000, pasta = path.join(AQUI, 'public') } = {}) {
  const arquivos = carregarArquivos(pasta);
  const salas = new Map();

  const servidor = http.createServer((req, res) => {
    const rota = req.url.split('?')[0];
    if (rota === '/saude') return res.writeHead(200, { 'content-type': 'text/plain' }).end('ok');
    const a = arquivos.get(rota === '/' ? '/index.html' : rota);
    if (!a || !['GET', 'HEAD'].includes(req.method)) return res.writeHead(404, { 'content-type': 'text/plain; charset=utf-8' }).end('Não achei.');
    const cab = { 'content-type': a.tipo, etag: a.etag, 'cache-control': 'no-cache', vary: 'accept-encoding', 'x-content-type-options': 'nosniff' };
    if (req.headers['if-none-match'] === a.etag) return res.writeHead(304, cab).end();
    let corpo = a.corpo;
    if (a.gzip && /\bgzip\b/.test(req.headers['accept-encoding'] ?? '')) { corpo = a.gzip; cab['content-encoding'] = 'gzip'; }
    cab['content-length'] = corpo.length;
    res.writeHead(200, cab).end(req.method === 'HEAD' ? undefined : corpo);
  });

  const wss = new WebSocketServer({ server: servidor, path: '/ws', maxPayload: 256 * 1024 });
  const enviar = (ws, msg) => { if (ws.readyState === 1) ws.send(JSON.stringify(msg)); };

  function difundir(sala) {
    for (const [id, ws] of sala.conexoes) if (sala.achar(id)) enviar(ws, sala.estadoPara(id));
    clearTimeout(sala.relogio);
    if (sala.fase === 'resultado') {
      sala.relogio = setTimeout(() => { sala.proxima(); difundir(sala); }, pausaResultado).unref();
    }
    clearTimeout(sala.faxina);
    if (!sala.conexoes.size) sala.faxina = setTimeout(() => { clearTimeout(sala.relogio); salas.delete(sala.codigo); }, vidaSalaVazia).unref();
  }

  function novaSala() {
    if (salas.size >= MAX_SALAS) throw new ErroDeJogo('O servidor está lotado. Tenta daqui a pouco.');
    let codigo;
    do codigo = Array.from({ length: 4 }, () => LETRAS[randomInt(LETRAS.length)]).join(''); while (salas.has(codigo));
    const sala = new Sala(codigo, baralho);
    sala.conexoes = new Map();
    salas.set(codigo, sala);
    return sala;
  }

  function soltar(ws, saiu) {
    const { sala, id } = ws;
    if (!sala) return;
    ws.sala = null;
    if (sala.conexoes.get(id) !== ws) return; // já reconectou por outra aba
    sala.conexoes.delete(id);
    if (saiu) sala.sair(id);
    else {
      sala.desconectar(id);
      setTimeout(() => { if (salas.has(sala.codigo) && !sala.conexoes.has(id)) { sala.desistirDeEsperar(id); difundir(sala); } }, tolerancia).unref();
    }
    difundir(sala);
  }

  function prender(ws, sala, jogador) {
    const antiga = sala.conexoes.get(jogador.id);
    ws.sala = sala;
    ws.id = jogador.id;
    sala.conexoes.set(jogador.id, ws);
    if (antiga && antiga !== ws) { antiga.sala = null; antiga.close(4000, 'aberto em outra aba'); }
    enviar(ws, { t: 'entrou', codigo: sala.codigo, token: jogador.token });
  }

  function tratar(ws, m) {
    if (m.t === 'criar' || m.t === 'entrar' || m.t === 'voltar') {
      if (ws.sala) soltar(ws, true);
      const codigo = String(m.codigo ?? '').trim().toUpperCase();
      let sala, jogador;
      if (m.t === 'criar') {
        sala = novaSala();
        try { jogador = sala.entrar(m.nome); } catch (e) { salas.delete(sala.codigo); throw e; }
      } else {
        sala = salas.get(codigo);
        jogador = m.t === 'voltar' ? sala?.voltar(m.token) : sala?.entrar(m.nome);
        if (!jogador) {
          if (m.t === 'voltar') return enviar(ws, { t: 'expirou' });
          throw new ErroDeJogo('Não achei essa sala. Confere o código.');
        }
      }
      prender(ws, sala, jogador);
      return difundir(sala);
    }
    const { sala, id } = ws;
    if (!sala) return;
    switch (m.t) {
      case 'cartas': sala.definirCartas(id, m.perguntas, m.respostas); break;
      case 'config': sala.configurar(id, m); break;
      case 'iniciar': sala.iniciar(id); break;
      case 'jogar': sala.jogar(id, m.ids); break;
      case 'escolher': sala.escolher(id, m.indice); break;
      case 'proxima': sala.proxima(id); break;
      case 'pular': sala.pular(id); break;
      case 'denovo': sala.denovo(id); break;
      case 'sair': return soltar(ws, true);
      default: return;
    }
    difundir(sala);
  }

  wss.on('connection', (ws) => {
    ws.vivo = true;
    ws.fichas = 30;
    ws.on('pong', () => { ws.vivo = true; });
    ws.on('error', () => {});
    ws.on('close', () => soltar(ws, false));
    ws.on('message', (dados) => {
      if (--ws.fichas < 0) return ws.close(1008, 'devagar');
      let m;
      try { m = JSON.parse(dados); } catch { return; }
      if (!m || typeof m !== 'object') return;
      try { tratar(ws, m); } catch (e) {
        if (!(e instanceof ErroDeJogo)) console.error(e);
        enviar(ws, { t: 'erro', msg: e instanceof ErroDeJogo ? e.message : 'Deu ruim no servidor.' });
      }
    });
  });

  const fichas = setInterval(() => { for (const ws of wss.clients) ws.fichas = Math.min(30, ws.fichas + 10); }, 1000);
  const batida = setInterval(() => {
    for (const ws of wss.clients) {
      if (!ws.vivo) { ws.terminate(); continue; }
      ws.vivo = false;
      ws.ping();
    }
  }, 25_000);
  servidor.on('close', () => {
    clearInterval(fichas); clearInterval(batida);
    for (const s of salas.values()) { clearTimeout(s.relogio); clearTimeout(s.faxina); }
  });
  servidor.encerrar = () => { for (const ws of wss.clients) ws.terminate(); wss.close(); servidor.close(); };
  return servidor;
}

if (process.argv[1] && path.resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  const porta = Number(process.env.PORT) || 3000;
  const s = criarServidor();
  s.listen(porta, () => console.log(`Velório de Domingo na porta ${porta}`));
  for (const sinal of ['SIGTERM', 'SIGINT']) process.on(sinal, () => { s.encerrar(); setTimeout(() => process.exit(0), 500).unref(); });
}
