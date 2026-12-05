/**
 * 局域网聊天室（零服务器 · 同一 WiFi 下多人实时互聊）
 *
 * 设计：
 *  1. UDP 广播 45210 —— 每 3 秒广播一次 HELLO 心跳，发现同网段成员；
 *     收到新成员回一个 JOIN 包，让对方立刻知道自己，12 秒无心跳自动剔除。
 *  2. TCP 直连 45211 —— 每条消息新建 TCP 连接送达每个在线成员，发完即关；
 *     比纯 UDP 广播可靠（不会丢消息），且不需要一台常驻主机。
 *  3. 设备 ID / 昵称 / 房间 / 最近 200 条消息用 preferences 本地持久化。
 *  4. 模拟器隔离网络下 UDP 广播收不到别的设备，提供「本机回环自测」
 *     走 127.0.0.1 全链路验证：发送 → TCP Server 接收 → 解析 → 回调。
 *
 * 数据包用 UTF-8 JSON + '\n' 分帧；TCP 接收端做粘包/拆包缓冲。
 */

import { socket } from '@kit.NetworkKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { util } from '@kit.ArkTS';
import { common } from '@kit.AbilityKit';
import { preferences } from '@kit.ArkData';

const DISCOVER_PORT: number = 45210;
const CHAT_PORT: number = 45211;
const STORE_NAME: string = 'lan_chat';
const MAX_HISTORY: number = 200;
const PEER_TIMEOUT: number = 12000;
const HEARTBEAT_MS: number = 3000;

const PALETTE: string[] = [
  '#0A59F7', '#0EA96E', '#D6408A', '#7B5CFA',
  '#E6820C', '#0E8FA9', '#D94838', '#5B6ABF'
];

/** 在线成员 */
export class ChatPeer {
  id: string = '';
  nick: string = '';
  ip: string = '';
  room: string = '';
  color: string = '';
  lastSeen: number = 0;
}

/** 一条聊天消息（系统提示也复用这个类） */
export class ChatMessage {
  key: string = '';
  id: string = '';
  nick: string = '';
  text: string = '';
  ts: number = 0;
  mine: boolean = false;
  system: boolean = false;
  color: string = '';
}

/** 线上传输包 */
export class ChatPacket {
  v: number = 1;
  id: string = '';
  nick: string = '';
  room: string = '';
  type: string = '';
  text: string = '';
  ts: number = 0;
  seq: number = 0;
  color: string = '';
}

/** 本地存储：设备身份 + 昵称 + 房间 + 聊天记录 */
export class ChatStore {
  private static ctx: common.UIAbilityContext | null = null;

  static init(ctx: common.UIAbilityContext): void {
    ChatStore.ctx = ctx;
  }

  private static async pref(): Promise<preferences.Preferences | null> {
    if (ChatStore.ctx === null) {
      return null;
    }
    try {
      return await preferences.getPreferences(ChatStore.ctx, STORE_NAME);
    } catch (err) {
      return null;
    }
  }

  /** 设备永久 ID，首次生成后不再变（消息去重与身份识别靠它） */
  static async deviceId(): Promise<string> {
    const p: preferences.Preferences | null = await ChatStore.pref();
    if (p === null) {
      return `guest-${Date.now()}`;
    }
    try {
      const old: string = (await p.get('device_id', '')) as string;
      if (old !== '') {
        return old;
      }
      const fresh: string = `d${Date.now().toString(36)}${Math.floor(Math.random() * 10000)}`;
      await p.put('device_id', fresh);
      await p.flush();
      return fresh;
    } catch (err) {
      return `guest-${Date.now()}`;
    }
  }

  static async nickname(): Promise<string> {
    const p: preferences.Preferences | null = await ChatStore.pref();
    if (p === null) {
      return '';
    }
    try {
      return (await p.get('nickname', '')) as string;
    } catch (err) {
      return '';
    }
  }

  static async setNickname(nick: string): Promise<void> {
    const p: preferences.Preferences | null = await ChatStore.pref();
    if (p === null) {
      return;
    }
    try {
      await p.put('nickname', nick);
      await p.flush();
    } catch (err) {
      // 忽略
    }
  }

  static async room(): Promise<string> {
    const p: preferences.Preferences | null = await ChatStore.pref();
    if (p === null) {
      return '大厅';
    }
    try {
      const r: string = (await p.get('room', '大厅')) as string;
      return r === '' ? '大厅' : r;
    } catch (err) {
      return '大厅';
    }
  }

  static async setRoom(room: string): Promise<void> {
    const p: preferences.Preferences | null = await ChatStore.pref();
    if (p === null) {
      return;
    }
    try {
      await p.put('room', room);
      await p.flush();
    } catch (err) {
      // 忽略
    }
  }

  static async history(): Promise<ChatMessage[]> {
    const p: preferences.Preferences | null = await ChatStore.pref();
    if (p === null) {
      return [];
    }
    try {
      const raw: string = (await p.get('history', '')) as string;
      return raw === '' ? [] : JSON.parse(raw) as ChatMessage[];
    } catch (err) {
      return [];
    }
  }

  static async saveHistory(list: ChatMessage[]): Promise<void> {
    const p: preferences.Preferences | null = await ChatStore.pref();
    if (p === null) {
      return;
    }
    try {
      const trimmed: ChatMessage[] = list.length > MAX_HISTORY
        ? list.slice(list.length - MAX_HISTORY)
        : list;
      await p.put('history', JSON.stringify(trimmed));
      await p.flush();
    } catch (err) {
      // 忽略
    }
  }

  static async clearHistory(): Promise<void> {
    const p: preferences.Preferences | null = await ChatStore.pref();
    if (p === null) {
      return;
    }
    try {
      await p.put('history', '');
      await p.flush();
    } catch (err) {
      // 忽略
    }
  }
}

/** 聊天室主服务：一个页面一个实例，退出页面必须 stop() */
export class ChatRoom {
  readonly discoverPort: number = DISCOVER_PORT;
  readonly chatPort: number = CHAT_PORT;

  private udp: socket.UDPSocket | null = null;
  private server: socket.TCPSocketServer | null = null;
  private timer: number = -1;
  private peers: Map<string, ChatPeer> = new Map<string, ChatPeer>();
  private seq: number = 0;
  private started: boolean = false;

  private myId: string = '';
  private myNick: string = '';
  private myRoom: string = '大厅';
  private myColor: string = '#0A59F7';

  /** 在线成员变化回调 */
  onPeers: (peers: ChatPeer[]) => void = () => {};
  /** 收到消息 / 系统提示回调 */
  onMessage: (msg: ChatMessage) => void = () => {};
  /** 运行状态回调（用于 UI 提示） */
  onStatus: (status: string) => void = () => {};

  async prepare(ctx: common.UIAbilityContext): Promise<void> {
    ChatStore.init(ctx);
    this.myId = await ChatStore.deviceId();
    this.myNick = await ChatStore.nickname();
    this.myRoom = await ChatStore.room();
    this.myColor = ChatRoom.colorOf(this.myId);
  }

  get id(): string {
    return this.myId;
  }

  get nick(): string {
    return this.myNick;
  }

  get room(): string {
    return this.myRoom;
  }

  get isRunning(): boolean {
    return this.started;
  }

  /** 修改昵称并立即广播给同房间成员 */
  async setNick(nick: string): Promise<void> {
    this.myNick = nick;
    await ChatStore.setNickname(nick);
    if (this.started) {
      this.broadcast('hello');
    }
  }

  /** 切换房间：清空在线成员，重新发现 */
  async setRoom(room: string): Promise<void> {
    this.myRoom = room === '' ? '大厅' : room;
    await ChatStore.setRoom(this.myRoom);
    this.peers.clear();
    this.onPeers(this.peerList());
    if (this.started) {
      this.broadcast('hello');
    }
  }

  /** 启动 UDP 发现 + TCP 服务端 */
  async start(): Promise<void> {
    if (this.started) {
      return;
    }
    this.started = true;

    // --- TCP 服务端：接收别人发给自己的消息 ---
    try {
      const server: socket.TCPSocketServer = socket.constructTCPSocketServerInstance();
      server.on('connect', (conn: socket.TCPSocketConnection) => {
        let buffer: string = '';
        conn.on('message', (info: socket.SocketMessageInfo) => {
          buffer += ChatRoom.decode(info.message);
          let idx: number = buffer.indexOf('\n');
          while (idx >= 0) {
            const line: string = buffer.substring(0, idx);
            buffer = buffer.substring(idx + 1);
            if (line.length > 0) {
              this.handlePacket(line, false, '');
            }
            idx = buffer.indexOf('\n');
          }
        });
      });
      await server.listen({
        address: '0.0.0.0', port: CHAT_PORT, family: 1
      } as socket.NetAddress);
      this.server = server;
    } catch (err) {
      const e = err as BusinessError;
      this.onStatus(`TCP 监听失败：${e.code ?? 0} ${e.message ?? ''}`);
    }

    // --- UDP 广播：发现同伴 ---
    try {
      const udp: socket.UDPSocket = socket.constructUDPSocketInstance();
      // ★ SDK 硬性要求：setExtraOptions 必须在 bind 成功后调用，
      //   反过来会得到 2301009 Bad file descriptor（真机同样失败）。
      await udp.bind({
        address: '0.0.0.0', port: DISCOVER_PORT, family: 1
      } as socket.NetAddress);
      await udp.setExtraOptions({
        broadcast: true,
        reuseAddress: true
      } as socket.UDPExtraOptions);
      udp.on('message', (info: socket.SocketMessageInfo) => {
        this.handlePacket(ChatRoom.decode(info.message), true, info.remoteInfo.address);
      });
      this.udp = udp;
      this.onStatus('已加入局域网 · 正在发现同伴');
    } catch (err) {
      const e = err as BusinessError;
      this.onStatus(`广播不可用（${e.code ?? 0}），可用「回环自测」验证消息链路`);
    }

    this.broadcast('hello');
    this.timer = setInterval(() => {
      this.broadcast('hello');
      this.prune();
    }, HEARTBEAT_MS);
  }

  /** 停止所有 socket 与心跳 */
  stop(): void {
    if (this.timer >= 0) {
      clearInterval(this.timer);
      this.timer = -1;
    }
    this.broadcast('leave');
    try {
      if (this.udp !== null) {
        this.udp.close();
      }
    } catch (err) {
      // 忽略
    }
    try {
      if (this.server !== null) {
        this.server.close();
      }
    } catch (err) {
      // 忽略
    }
    this.udp = null;
    this.server = null;
    this.peers.clear();
    this.started = false;
  }

  /** 发送一条文本消息：本地立即上屏 + TCP 直连每个在线成员 */
  async send(text: string): Promise<boolean> {
    const body: string = text.trim();
    if (body === '') {
      return false;
    }
    this.seq++;
    const packet: ChatPacket = this.makePacket('msg', body);

    // 自己先上屏
    const mine: ChatMessage = new ChatMessage();
    mine.key = `${packet.id}:${packet.seq}`;
    mine.id = packet.id;
    mine.nick = this.myNick;
    mine.text = body;
    mine.ts = packet.ts;
    mine.mine = true;
    mine.system = false;
    mine.color = this.myColor;
    this.onMessage(mine);

    // 逐个 TCP 直连投递
    let delivered: number = 0;
    const list: ChatPeer[] = this.peerList();
    for (let i = 0; i < list.length; i++) {
      if (await this.deliver(list[i].ip, packet)) {
        delivered++;
      }
    }
    return delivered > 0 || list.length === 0;
  }

  /** 本机回环自测：发给自己的 TCP 端口，验证全链路 */
  async selfTest(): Promise<void> {
    const packet: ChatPacket = this.makePacket('ping', '本机回环自测');
    await this.deliver('127.0.0.1', packet);
  }

  /** 当前在线成员（不含自己），按最近上线时间排序 */
  peerList(): ChatPeer[] {
    const list: ChatPeer[] = [];
    this.peers.forEach((p: ChatPeer) => {
      if (p.id !== this.myId && p.room === this.myRoom) {
        list.push(p);
      }
    });
    list.sort((a: ChatPeer, b: ChatPeer) => b.lastSeen - a.lastSeen);
    return list;
  }

  /** 清掉超时成员（离开 WiFi / 杀掉 app 不会发 leave） */
  private prune(): void {
    const now: number = Date.now();
    const dead: ChatPeer[] = [];
    this.peers.forEach((p: ChatPeer) => {
      if (now - p.lastSeen > PEER_TIMEOUT) {
        dead.push(p);
      }
    });
    if (dead.length === 0) {
      return;
    }
    for (let i = 0; i < dead.length; i++) {
      this.peers.delete(dead[i].id);
      this.onMessage(ChatRoom.systemMessage(`${dead[i].nick} 已离开房间`));
    }
    this.onPeers(this.peerList());
  }

  /** UDP 广播一个包（HELLO / JOIN / LEAVE） */
  private broadcast(type: string): void {
    if (this.udp === null) {
      return;
    }
    const packet: ChatPacket = this.makePacket(type, '');
    try {
      this.udp.send({
        data: JSON.stringify(packet) + '\n',
        address: { address: '255.255.255.255', port: DISCOVER_PORT, family: 1 } as socket.NetAddress
      } as socket.UDPSendOptions);
    } catch (err) {
      // 网络切换瞬间可能失败，交给下一次心跳重试
    }
  }

  /** TCP 直连投递一个包 */
  private async deliver(ip: string, packet: ChatPacket): Promise<boolean> {
    let tcp: socket.TCPSocket | null = null;
    try {
      tcp = socket.constructTCPSocketInstance();
      await tcp.bind({ address: '0.0.0.0', port: 0, family: 1 } as socket.NetAddress);
      await tcp.connect({
        address: { address: ip, port: CHAT_PORT, family: 1 } as socket.NetAddress
      } as socket.TCPConnectOptions);
      await tcp.send({
        data: JSON.stringify(packet) + '\n',
        encoding: 'UTF-8'
      } as socket.TCPSendOptions);
      return true;
    } catch (err) {
      return false;
    } finally {
      try {
        if (tcp !== null) {
          tcp.close();
        }
      } catch (err) {
        // 忽略
      }
    }
  }

  /** 解析并分发收到的数据包 */
  private handlePacket(raw: string, viaUdp: boolean, fromIp: string): void {
    let packet: ChatPacket | null = null;
    try {
      packet = JSON.parse(raw) as ChatPacket;
    } catch (err) {
      return;
    }
    // 自测包由自己发出、经 TCP 服务端绕回，必须放行（其他自发包仍按 ID 去重丢弃）
    const selfPing: boolean = packet !== null && packet.type === 'ping' && packet.id === this.myId;
    if (packet === null || packet.v !== 1 || packet.id === '' ||
      (packet.id === this.myId && !selfPing)) {
      return;
    }
    if (packet.room !== this.myRoom) {
      return;
    }

    if (viaUdp) {
      if (packet.type !== 'hello' && packet.type !== 'join' && packet.type !== 'leave') {
        return;
      }
      if (packet.type === 'leave') {
        if (this.peers.has(packet.id)) {
          this.peers.delete(packet.id);
          this.onMessage(ChatRoom.systemMessage(`${packet.nick} 已离开房间`));
          this.onPeers(this.peerList());
        }
        return;
      }
      const old: ChatPeer | undefined = this.peers.get(packet.id);
      const fresh: boolean = old === undefined;
      const peer: ChatPeer = old === undefined ? new ChatPeer() : old;
      peer.id = packet.id;
      peer.nick = packet.nick;
      peer.room = packet.room;
      peer.color = packet.color;
      peer.lastSeen = Date.now();
      if (fresh) {
        peer.ip = fromIp;
      }
      this.peers.set(packet.id, peer);
      if (fresh) {
        this.onMessage(ChatRoom.systemMessage(`${packet.nick} 加入了房间`));
        // 立刻回一个 JOIN，让对方也看到自己
        this.broadcast('join');
      }
      this.onPeers(this.peerList());
      return;
    }

    // TCP 消息
    if (packet.type === 'msg') {
      const msg: ChatMessage = new ChatMessage();
      msg.key = `${packet.id}:${packet.seq}`;
      msg.id = packet.id;
      msg.nick = packet.nick;
      msg.text = packet.text;
      msg.ts = packet.ts;
      msg.mine = false;
      msg.system = false;
      msg.color = packet.color;
      this.onMessage(msg);
      return;
    }
    if (packet.type === 'ping') {
      this.onMessage(ChatRoom.systemMessage('✓ 本机回环正常：消息已成功送达 TCP 服务端'));
    }
  }

  private makePacket(type: string, text: string): ChatPacket {
    const p: ChatPacket = new ChatPacket();
    p.v = 1;
    p.id = this.myId;
    p.nick = this.myNick;
    p.room = this.myRoom;
    p.type = type;
    p.text = text;
    p.ts = Date.now();
    p.seq = this.seq;
    p.color = this.myColor;
    return p;
  }

  private static systemMessage(text: string): ChatMessage {
    const m: ChatMessage = new ChatMessage();
    m.key = `sys:${Date.now()}:${Math.floor(Math.random() * 10000)}`;
    m.text = text;
    m.ts = Date.now();
    m.system = true;
    return m;
  }

  /** 按设备 ID 取一个稳定的头像色 */
  static colorOf(id: string): string {
    let sum: number = 0;
    for (let i = 0; i < id.length; i++) {
      sum += id.charCodeAt(i);
    }
    return PALETTE[sum % PALETTE.length];
  }

  /** ArrayBuffer(UTF-8) -> string */
  private static decode(buf: ArrayBuffer): string {
    try {
      const dec: util.TextDecoder = util.TextDecoder.create('utf-8');
      return dec.decodeWithStream(new Uint8Array(buf));
    } catch (err) {
      return '';
    }
  }
}
