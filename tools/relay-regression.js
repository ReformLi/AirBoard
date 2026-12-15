'use strict';

/**
 * AirBoard 多客户端 draw_relay 回归脚本（零依赖，Node 16+）
 *
 * 校验点：
 *  1. 两个客户端连接后都收到 hello（canDraw=true）
 *  2. A 画 pen / rect / arrow，B 收到对应 draw_start(tool) / draw_move / draw_end 回放
 *  3. A 撤销，B 收到 origin=undo 且 strokeId 匹配
 *  4. B 反向画箭头，A 收到回放（双向互看）
 *  5. B 按 strokeId 撤销，A 收到 undo
 *  6. A 清空，A/B 都收到 clear_ack 且 rev 递增
 *  7. 发送方不接收自己的 draw_relay（服务端不回显）\n *  8. 新观众 state_snapshot：包含全部有效笔画、保留 lineWidth 与采样点、形状仅首尾两点\n *  9. 撤销后加入的新客户端，快照不含已撤销笔画，并继续正常接收增量
 *
 * 用法：
 *   node tools/relay-regression.js --host 127.0.0.1 --port 18080 --code 123456
 */

const net = require('net');
const crypto = require('crypto');

const WS_GUID = '258EAFA5-E914-47DA-95CA-C5AB0DC85B11';

function parseArgs(argv) {
  const args = { host: '127.0.0.1', port: 8080, code: '', timeout: 5000 };
  for (let i = 2; i < argv.length; i += 1) {
    const key = argv[i];
    const value = argv[i + 1];
    if (key === '--host') { args.host = value; i += 1; }
    else if (key === '--port') { args.port = Number(value); i += 1; }
    else if (key === '--code') { args.code = value; i += 1; }
    else if (key === '--timeout') { args.timeout = Number(value); i += 1; }
  }
  return args;
}

function encodeFrame(text) {
  const payload = Buffer.from(text, 'utf8');
  const length = payload.length;
  let headerLength = 2;
  if (length >= 126 && length <= 65535) {
    headerLength = 4;
  } else if (length > 65535) {
    headerLength = 10;
  }
  const frame = Buffer.alloc(headerLength + 4 + length);
  frame[0] = 0x81;
  let offset = 2;
  if (headerLength === 2) {
    frame[1] = 0x80 | length;
  } else if (headerLength === 4) {
    frame[1] = 0x80 | 126;
    frame.writeUInt16BE(length, 2);
    offset = 4;
  } else {
    frame[1] = 0x80 | 127;
    frame.writeUInt32BE(0, 2);
    frame.writeUInt32BE(length, 6);
    offset = 10;
  }
  const mask = crypto.randomBytes(4);
  mask.copy(frame, offset);
  for (let i = 0; i < length; i += 1) {
    frame[offset + 4 + i] = payload[i] ^ mask[i % 4];
  }
  return frame;
}

function parseFrames(state, chunk, onMessage) {
  state.buffer = Buffer.concat([state.buffer, chunk]);
  for (;;) {
    const buffer = state.buffer;
    if (buffer.length < 2) {
      return;
    }
    const opcode = buffer[0] & 0x0f;
    const masked = (buffer[1] & 0x80) !== 0;
    let length = buffer[1] & 0x7f;
    let offset = 2;
    if (length === 126) {
      if (buffer.length < 4) { return; }
      length = buffer.readUInt16BE(2);
      offset = 4;
    } else if (length === 127) {
      if (buffer.length < 10) { return; }
      length = Number(buffer.readBigUInt64BE(2));
      offset = 10;
    }
    const maskOffset = offset;
    if (masked) {
      offset += 4;
    }
    if (buffer.length < offset + length) {
      return;
    }
    const payload = buffer.subarray(offset, offset + length);
    if (masked) {
      for (let i = 0; i < length; i += 1) {
        payload[i] ^= buffer[maskOffset + (i % 4)];
      }
    }
    state.buffer = buffer.subarray(offset + length);
    if (opcode === 0x9) {
      state.socket.write(encodeControlFrame(0xA, payload));
      continue;
    }
    if (opcode === 0x8) {
      state.closed = true;
      return;
    }
    if (opcode === 0x1) {
      onMessage(payload.toString('utf8'));
    }
  }
}

function encodeControlFrame(opcode, data) {
  const mask = crypto.randomBytes(4);
  const frame = Buffer.alloc(2 + 4 + data.length);
  frame[0] = 0x80 | opcode;
  frame[1] = 0x80 | data.length;
  mask.copy(frame, 2);
  for (let i = 0; i < data.length; i += 1) {
    frame[6 + i] = data[i] ^ mask[i % 4];
  }
  return frame;
}

class WsClient {
  constructor(host, port, code, name) {
    this.host = host;
    this.port = port;
    this.code = code;
    this.name = name;
    this.messages = [];
    this.cursor = 0;
    this.waiters = [];
    this.closed = false;
  }

  open() {
    return new Promise((resolve, reject) => {
      const socket = net.connect(this.port, this.host);
      this.socket = socket;
      const key = crypto.randomBytes(16).toString('base64');
      let handshakeDone = false;
      let pending = Buffer.alloc(0);
      const state = { buffer: Buffer.alloc(0), socket, closed: false };
      const timer = setTimeout(() => reject(new Error(`${this.name}: handshake timeout`)), 5000);

      socket.on('connect', () => {
        socket.write(
          `GET /ws?code=${encodeURIComponent(this.code)} HTTP/1.1\r\n` +
          `Host: ${this.host}:${this.port}\r\n` +
          'Upgrade: websocket\r\n' +
          'Connection: Upgrade\r\n' +
          `Sec-WebSocket-Key: ${key}\r\n` +
          'Sec-WebSocket-Version: 13\r\n\r\n'
        );
      });

      socket.on('data', (chunk) => {
        if (!handshakeDone) {
          pending = Buffer.concat([pending, chunk]);
          const end = pending.indexOf('\r\n\r\n');
          if (end < 0) {
            return;
          }
          const head = pending.subarray(0, end).toString('utf8');
          const rest = pending.subarray(end + 4);
          if (!head.startsWith('HTTP/1.1 101')) {
            clearTimeout(timer);
            reject(new Error(`${this.name}: handshake rejected -> ${head.split('\r\n')[0]}`));
            socket.destroy();
            return;
          }
          const expected = crypto.createHash('sha1').update(key + WS_GUID).digest('base64');
          if (!head.includes(expected)) {
            clearTimeout(timer);
            reject(new Error(`${this.name}: bad Sec-WebSocket-Accept`));
            socket.destroy();
            return;
          }
          handshakeDone = true;
          clearTimeout(timer);
          resolve(this);
          if (rest.length > 0) {
            parseFrames(state, rest, (text) => this.onText(text));
          }
          return;
        }
        parseFrames(state, chunk, (text) => this.onText(text));
      });

      socket.on('close', () => {
        this.closed = true;
        for (const waiter of this.waiters.splice(0)) {
          waiter.reject(new Error(`${this.name}: socket closed while waiting`));
        }
      });
      socket.on('error', (error) => {
        if (!handshakeDone) {
          clearTimeout(timer);
          reject(error);
        }
      });
    });
  }

  onText(text) {
    let message;
    try {
      message = JSON.parse(text);
    } catch (error) {
      return;
    }
    this.messages.push(message);
    for (let i = 0; i < this.waiters.length; i += 1) {
      const waiter = this.waiters[i];
      if (waiter.match(message)) {
        this.waiters.splice(i, 1);
        waiter.resolve(message);
        return;
      }
    }
  }

  send(type, data) {
    const message = { v: 1, type, seq: 0, ts: Date.now(), data: data || {} };
    this.socket.write(encodeFrame(JSON.stringify(message)));
  }

  waitFor(match, description = '', timeout = 5000) {
    for (let i = this.cursor; i < this.messages.length; i += 1) {
      if (match(this.messages[i])) {
        this.cursor = i + 1;
        return Promise.resolve(this.messages[i]);
      }
    }
    return new Promise((resolve, reject) => {
      const timer = setTimeout(() => {
        const index = this.waiters.indexOf(waiter);
        if (index >= 0) {
          this.waiters.splice(index, 1);
        }
        reject(new Error(`${this.name}: timeout waiting for ${description || 'message'}`));
      }, timeout);
      const waiter = {
        match,
        resolve: (message) => {
          clearTimeout(timer);
          for (let i = this.cursor; i < this.messages.length; i += 1) {
            if (this.messages[i] === message) {
              this.cursor = i + 1;
              break;
            }
          }
          resolve(message);
        },
        reject: (error) => {
          clearTimeout(timer);
          reject(error);
        }
      };
      this.waiters.push(waiter);
    });
  }

  close() {
    try {
      this.socket.write(encodeControlFrame(0x8, Buffer.alloc(0)));
      this.socket.end();
    } catch (error) {
      /* ignore */
    }
  }
}

let passed = 0;

function check(condition, description) {
  if (condition) {
    passed += 1;
    console.log(`  PASS  ${description}`);
    return;
  }
  throw new Error(`FAIL: ${description}`);
}

function relayOf(message, origin) {
  return message.type === 'draw_relay' && message.data && message.data.origin === origin;
}

function countOwnRelays(client, fromId) {
  return client.messages.filter((message) =>
    message.type === 'draw_relay' && message.data && message.data.from === fromId).length;
}

async function main() {
  const args = parseArgs(process.argv);
  if (!args.code) {
    throw new Error('missing --code <配对码>');
  }
  const timeout = args.timeout;
  console.log(`AirBoard relay regression -> ${args.host}:${args.port} code=${args.code}`);

  const a = new WsClient(args.host, args.port, args.code, 'A');
  const b = new WsClient(args.host, args.port, args.code, 'B');

  try {
    await a.open();
    const helloA = await a.waitFor((message) => message.type === 'hello', 'hello(A)', timeout);
    console.log(`\n[1] 连接与握手`);
    check(helloA.data.canDraw === true, 'A 收到 hello 且 canDraw=true');

    await b.open();
    const helloB = await b.waitFor((message) => message.type === 'hello', 'hello(B)', timeout);
    check(typeof helloB.data.rev === 'number', 'B 收到 hello 且带 rev');

    console.log(`\n[2] A 画笔 -> B 回放`);
    a.send('draw_start', {
      strokeId: 'ra-pen', tool: 'pen', color: '#FF3B30', lineWidth: 4,
      refWidth: 1080, point: { x: 0.10, y: 0.10 }, pointerId: 1
    });
    const penStart = await b.waitFor((message) => relayOf(message, 'draw_start'), 'pen start relay', timeout);
    check(penStart.data.tool === 'pen' && penStart.data.strokeId === 'ra-pen', 'B 收到 pen draw_start 且 tool 正确');
    check(penStart.data.color === '#FF3B30' && penStart.data.lineWidth === 4, 'B 收到颜色与线宽');

    a.send('draw_move', { strokeId: 'ra-pen', points: [{ x: 0.15, y: 0.12 }, { x: 0.20, y: 0.14 }] });
    const penMove = await b.waitFor((message) => relayOf(message, 'draw_move'), 'pen move relay', timeout);
    check(penMove.data.points.length === 2, 'B 收到 2 个采样点');
    a.send('draw_end', { strokeId: 'ra-pen' });
    await b.waitFor((message) => relayOf(message, 'draw_end'), 'pen end relay', timeout);
    check(true, 'B 收到 pen draw_end');

    console.log(`\n[3] A 矩形 / 箭头 -> B 回放`);
    a.send('draw_start', {
      strokeId: 'ra-rect', tool: 'rect', color: '#4D8DFF', lineWidth: 4,
      refWidth: 1080, point: { x: 0.20, y: 0.30 }
    });
    const rectStart = await b.waitFor((message) => relayOf(message, 'draw_start'), 'rect start relay', timeout);
    check(rectStart.data.tool === 'rect', 'B 收到 rect draw_start');
    a.send('draw_move', { strokeId: 'ra-rect', points: [{ x: 0.55, y: 0.65 }] });
    const rectMove = await b.waitFor((message) => relayOf(message, 'draw_move'), 'rect move relay', timeout);
    const rectEndPoint = rectMove.data.points[rectMove.data.points.length - 1];
    check(Math.abs(rectEndPoint.x - 0.55) < 1e-6 && Math.abs(rectEndPoint.y - 0.65) < 1e-6,
      'B 收到矩形终点坐标');
    a.send('draw_end', { strokeId: 'ra-rect' });
    await b.waitFor((message) => relayOf(message, 'draw_end'), 'rect end relay', timeout);

    a.send('draw_start', {
      strokeId: 'ra-arrow', tool: 'arrow', color: '#34C77B', lineWidth: 4,
      refWidth: 1080, point: { x: 0.70, y: 0.20 }
    });
    const arrowStart = await b.waitFor((message) => relayOf(message, 'draw_start'), 'arrow start relay', timeout);
    check(arrowStart.data.tool === 'arrow', 'B 收到 arrow draw_start');
    a.send('draw_move', { strokeId: 'ra-arrow', points: [{ x: 0.85, y: 0.40 }] });
    await b.waitFor((message) => relayOf(message, 'draw_move'), 'arrow move relay', timeout);
    a.send('draw_end', { strokeId: 'ra-arrow' });
    await b.waitFor((message) => relayOf(message, 'draw_end'), 'arrow end relay', timeout);
    check(true, 'B 收到 arrow 终点与 draw_end');

    console.log(`\n[4] A 撤销 -> B 同步删除`);
    a.send('undo', {});
    const undoA = await b.waitFor((message) => relayOf(message, 'undo'), 'undo relay', timeout);
    check(undoA.data.strokeId === 'ra-arrow', 'B 收到 undo 且 strokeId 为最后画的箭头');

    console.log(`\n[5] B 反向画箭头 -> A 回放`);
    b.send('draw_start', {
      strokeId: 'rb-arrow', tool: 'arrow', color: '#FF3B30', lineWidth: 4,
      refWidth: 1080, point: { x: 0.30, y: 0.75 }
    });
    const backStart = await a.waitFor((message) => relayOf(message, 'draw_start'), 'reverse arrow start', timeout);
    check(backStart.data.tool === 'arrow' && backStart.data.from !== undoA.data.from,
      'A 收到 B 的 arrow draw_start（from 为 B 的连接 id）');
    b.send('draw_move', { strokeId: 'rb-arrow', points: [{ x: 0.45, y: 0.60 }] });
    await a.waitFor((message) => relayOf(message, 'draw_move'), 'reverse arrow move', timeout);
    b.send('draw_end', { strokeId: 'rb-arrow' });
    await a.waitFor((message) => relayOf(message, 'draw_end'), 'reverse arrow end', timeout);
    check(true, 'A 收到 B 的 draw_move / draw_end');

    console.log(`\n[6] B 按 strokeId 撤销 -> A 同步`);
    b.send('undo', { strokeId: 'rb-arrow' });
    const undoB = await a.waitFor((message) => relayOf(message, 'undo'), 'reverse undo relay', timeout);
    check(undoB.data.strokeId === 'rb-arrow', 'A 收到 B 的 undo 且 strokeId 匹配');

    console.log(`\n[7] 清空 -> 双方 clear_ack`);
    const revBefore = helloB.data.rev;
    a.send('clear_all', { scope: 'all' });
    const ackA = await a.waitFor((message) => message.type === 'clear_ack', 'clear_ack(A)', timeout);
    const ackB = await b.waitFor((message) => message.type === 'clear_ack', 'clear_ack(B)', timeout);
    check(ackA.data.rev > revBefore && ackB.data.rev === ackA.data.rev, 'A/B 都收到 clear_ack 且 rev 递增');

    console.log(`\n[8] 发送方不回显`);
    check(countOwnRelays(a, undoA.data.from) === 0, 'A 未收到自己笔画的 draw_relay');
    check(countOwnRelays(b, backStart.data.from) === 0, 'B 未收到自己笔画的 draw_relay');

    const b2 = new WsClient(args.host, args.port, args.code, 'B2');
    const c = new WsClient(args.host, args.port, args.code, 'C');
    try {
      console.log(`\n[9] 新观众全量快照：先画 3 条再让 B2 中途加入`);
      a.send('clear_all', { scope: 'all' });
      await a.waitFor((message) => message.type === 'clear_ack', 'clear_ack(A) before snapshot', timeout);
      await b.waitFor((message) => message.type === 'clear_ack', 'clear_ack(B) before snapshot', timeout);

      a.send('draw_start', {
        strokeId: 'snap-pen', tool: 'pen', color: '#4D8DFF', lineWidth: 8,
        refWidth: 1080, point: { x: 0.10, y: 0.10 }
      });
      a.send('draw_move', { strokeId: 'snap-pen', points: [{ x: 0.20, y: 0.20 }, { x: 0.30, y: 0.25 }] });
      a.send('draw_end', { strokeId: 'snap-pen' });
      a.send('draw_start', {
        strokeId: 'snap-rect', tool: 'rect', color: '#34C77B', lineWidth: 2,
        refWidth: 1080, point: { x: 0.40, y: 0.40 }
      });
      a.send('draw_move', { strokeId: 'snap-rect', points: [{ x: 0.60, y: 0.70 }] });
      a.send('draw_end', { strokeId: 'snap-rect' });
      a.send('draw_start', {
        strokeId: 'snap-arrow', tool: 'arrow', color: '#FF3B30', lineWidth: 4,
        refWidth: 1080, point: { x: 0.70, y: 0.20 }
      });
      a.send('draw_move', { strokeId: 'snap-arrow', points: [{ x: 0.90, y: 0.50 }] });
      a.send('draw_end', { strokeId: 'snap-arrow' });
      await new Promise((resolve) => setTimeout(resolve, 300));

      await b2.open();
      const helloB2 = await b2.waitFor((message) => message.type === 'hello', 'hello(B2)', timeout);
      check(typeof helloB2.data.clientId === 'string' && helloB2.data.clientId.length > 0,
        'hello 携带 clientId');
      const snapB = await b2.waitFor((message) => message.type === 'state_snapshot', 'snapshot(B2)', timeout);
      check(snapB.data.strokes.length === 3, 'B2 快照包含 3 条有效笔画');
      const snapIds = snapB.data.strokes.map((stroke) => stroke.strokeId);
      check(snapIds.indexOf('snap-pen') >= 0 && snapIds.indexOf('snap-rect') >= 0 &&
        snapIds.indexOf('snap-arrow') >= 0, '快照包含 pen / rect / arrow');
      const snapPen = snapB.data.strokes.filter((stroke) => stroke.strokeId === 'snap-pen')[0];
      check(snapPen.lineWidth === 8 && snapPen.points.length === 3,
        '快照保留粗线 lineWidth=8 与全部采样点');
      const snapRect = snapB.data.strokes.filter((stroke) => stroke.strokeId === 'snap-rect')[0];
      check(snapRect.tool === 'rect' && snapRect.points.length === 2,
        '形状快照只保留首尾两点');
      check(snapB.data.rev === helloB2.data.rev, '快照 rev 与 hello 一致');

      console.log(`\n[10] A 撤销后 C 加入 -> 快照不含已撤销笔画`);
      a.send('undo', {});
      const undoSnap = await b2.waitFor((message) => relayOf(message, 'undo'), 'undo relay(B2)', timeout);
      check(undoSnap.data.strokeId === 'snap-arrow', 'B2 收到撤销箭头回放');

      await c.open();
      const helloC = await c.waitFor((message) => message.type === 'hello', 'hello(C)', timeout);
      const snapC = await c.waitFor((message) => message.type === 'state_snapshot', 'snapshot(C)', timeout);
      check(snapC.data.strokes.length === 2, 'C 快照只剩 2 条笔画');
      check(!snapC.data.strokes.some((stroke) => stroke.strokeId === 'snap-arrow'),
        'C 快照不包含已撤销的箭头');
      check(snapC.data.rev === snapB.data.rev, '撤销不改变 rev，快照 rev 保持一致');

      console.log(`\n[11] 新客户端继续接收增量`);
      a.send('draw_start', {
        strokeId: 'snap-late', tool: 'pen', color: '#FF3B30', lineWidth: 2,
        refWidth: 1080, point: { x: 0.15, y: 0.85 }
      });
      const lateStart = await c.waitFor((message) => relayOf(message, 'draw_start'), 'late relay(C)', timeout);
      check(lateStart.data.strokeId === 'snap-late' && lateStart.data.from === undoSnap.data.from,
        'C 快照后继续收到增量 draw_relay');
      a.send('draw_move', { strokeId: 'snap-late', points: [{ x: 0.25, y: 0.80 }] });
      await c.waitFor((message) => relayOf(message, 'draw_move'), 'late move(C)', timeout);
      a.send('draw_end', { strokeId: 'snap-late' });
      await c.waitFor((message) => relayOf(message, 'draw_end'), 'late end(C)', timeout);
      check(helloC.data.clientId !== helloB2.data.clientId, '不同连接分配不同 clientId');

      a.send('clear_all', { scope: 'all' });
      await a.waitFor((message) => message.type === 'clear_ack', 'final clear', timeout);
    } finally {
      b2.close();
      c.close();
    }

    console.log(`\nALL PASS (${passed} checks)`);
  } finally {
    a.close();
    b.close();
  }
}

main().catch((error) => {
  console.error(`\n${error.message}`);
  process.exitCode = 1;
});
