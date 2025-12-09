import socket
import threading
import serial
import time
import sys
import binascii
import math 

# ================= [설정 영역] =================
# SERIAL_PORT는 실행 시 입력받음
BAUD_RATE = 115200
SERVER_PORT = 9999
PACKET_SIZE = 7
START_PACKET = b'\x55\x00\x00\x00\x00\x00\x00'

STATUS_MAP = {
    0x00: "이동 중", 0x01: "⚡ 번개", 0x02: "❄️ 얼음", 0x03: "😈 악마", 0x0F: "🏁 완주"
}
# 맵의 정중앙 좌표 (2048x2048 맵 기준)
MAP_CENTER_X = 1024
MAP_CENTER_Y = 1024
# ==============================================

clients = [] 
finished_ranking = [] 
player_states = {}
lock = threading.Lock()

def format_hex(data):
    return binascii.hexlify(data).decode('utf-8').upper()

def calculate_score(payload):
    """
    [원형 트랙 최적화 - 각도 기반 점수 계산]
    중앙 기준 회전 각도(0~360)를 사용하여 위치 관계없이 정확한 순위 산출
    """
    try:
        x_pos = (payload[0] << 8) | payload[1]
        y_pos = (payload[2] << 8) | payload[3]
        info_byte = payload[4]
        
        lap = (info_byte >> 6) & 0x03
        
        # 접속 전이면 0점
        if y_pos >= 2000: return 0

        # 1. 중앙 기준 상대 좌표
        dx = x_pos - MAP_CENTER_X
        dy = y_pos - MAP_CENTER_Y
        
        # 2. 각도 계산 (atan2)
        radian = math.atan2(dy, dx)
        degree = math.degrees(radian)
        
        # 3. 트랙 방향(반시계)에 맞춰 0~360도 변환
        # 하단 출발(90도) -> 우측(0도) -> 상단(-90도) -> 좌측(180)
        # 변환: (90 - degree) % 360
        progress_angle = (90 - degree) % 360
        
        # 4. 최종 점수
        score = (lap * 360.0) + progress_angle

        return score
    except:
        return 0

def broadcast_ranking_loop():
    """0.2초마다 랭킹 계산 및 전송"""
    while True:
        time.sleep(0.2)
        with lock:
            if not clients: continue

            active_players = [c for c in clients if c in player_states]
            
            # 완주자 제외하고 달리는 사람끼리만 점수 비교
            racing_players = [p for p in active_players if p not in finished_ranking]
            racing_players.sort(key=lambda p: player_states[p]['score'], reverse=True)
            
            # 완주자가 무조건 1등 (리스트 앞쪽 배치)
            final_order = finished_ranking + racing_players
            
            for rank_idx, p_conn in enumerate(final_order):
                rank = rank_idx + 1
                if rank > 4: rank = 4
                try:
                    p_conn.sendall(bytes([0xC0, rank, 0, 0, 0, 0, 0]))
                except: pass

def relay_data(sender_conn, data):
    try: sender_idx = clients.index(sender_conn)
    except: return 

    payload = data[1:]
    status_byte = payload[5]
    event_type = status_byte & 0x0F 
    
    with lock:
        if sender_conn not in player_states:
            player_states[sender_conn] = {'score': 0, 'finished': False}
        
        # [완주 처리]
        if event_type == 0x0F:
            if sender_conn not in finished_ranking:
                finished_ranking.append(sender_conn)
                player_states[sender_conn]['finished'] = True
        
                finish_rank = len(finished_ranking)  # 1등, 2등, 3등...
                print(f"🏆 Player {sender_idx} {finish_rank}등으로 완주!")
        
        # [점수 업데이트]
        if sender_conn not in finished_ranking:
            score = calculate_score(payload)
            player_states[sender_conn]['score'] = score

    if event_type in [1, 2, 3]:
        print(f"⚔️ Player {sender_idx} 공격: {STATUS_MAP.get(event_type)}")

    with lock:
        for i, receiver in enumerate(clients):
            if receiver == sender_conn: continue
            diff = (sender_idx - i) % 4
            new_header = b'\xAA'
            if diff == 1:   new_header = b'\xB1'
            elif diff == 2: new_header = b'\xB2'
            elif diff == 3: new_header = b'\xB3'
            try: receiver.sendall(new_header + payload)
            except: pass

def broadcast_start():
    with lock:
        print("\n📢 게임 시작!\n")
        finished_ranking.clear()
        player_states.clear()
        for client in clients:
            try: client.sendall(START_PACKET)
            except: pass

def server_thread_func():
    server = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
    server.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    server.bind(('0.0.0.0', SERVER_PORT))
    server.listen(4)
    print(f"\n[서버] {SERVER_PORT} 포트 대기 중 (Angle Ranking)")
    
    threading.Thread(target=broadcast_ranking_loop, daemon=True).start()
    
    def input_monitor():
        while True:
            if sys.stdin.readline(): broadcast_start()
    threading.Thread(target=input_monitor, daemon=True).start()

    while True:
        conn, addr = server.accept()
        conn.setsockopt(socket.IPPROTO_TCP, socket.TCP_NODELAY, 1)
        with lock:
            if len(clients) < 4:
                clients.append(conn)
                print(f"[접속] {addr[0]} ({len(clients)}/4)")
                threading.Thread(target=client_handler_wrapper, args=(conn,), daemon=True).start()
            else: conn.close()

def client_handler_wrapper(conn):
    while True:
        try:
            data = b''
            while len(data) < PACKET_SIZE:
                chunk = conn.recv(PACKET_SIZE - len(data))
                if not chunk: raise Exception
                data += chunk
            if data[0] == 0xAA: relay_data(conn, data)
        except:
            with lock:
                if conn in clients: clients.remove(conn)
                if conn in finished_ranking: finished_ranking.remove(conn)
                if conn in player_states: del player_states[conn]
            conn.close()
            break

def handle_serial_to_socket(ser, sock):
    while True:
        try:
            if ser.read(1) == b'\xAA':
                data = ser.read(6)
                if len(data) == 6: sock.sendall(b'\xAA' + data)
        except: break

def handle_socket_to_serial(sock, ser):
    while True:
        try:
            data = b''
            while len(data) < PACKET_SIZE:
                chunk = sock.recv(PACKET_SIZE - len(data))
                if not chunk: return
                data += chunk
            ser.write(data)
        except: break

if __name__ == "__main__":
    print("=== 카트라이더 서버 (최종 수정판) ===")
    
    # 1. COM 포트 입력
    port_input = input("COM 포트 번호만 입력 (예: 4, 엔터=COM3): ").strip()
    if port_input == "": SERIAL_PORT = "COM3"
    elif port_input.isdigit(): SERIAL_PORT = f"COM{port_input}"
    else: SERIAL_PORT = port_input.upper()

    try:      
        ser = serial.Serial(SERIAL_PORT, BAUD_RATE, timeout=1)
        print(f"✅ FPGA 연결 성공: {SERIAL_PORT}")
    except Exception as e:
        print(f"❌ FPGA 연결 실패: {e}")
        input("엔터 키를 누르면 종료합니다...")
        sys.exit()

    # 2. 역할 및 IP 입력 
    print("1. 방장 (서버 실행 + 참가)")
    print("2. 참가자 (다른 방에 접속)")
    role = input("선택: ").strip()
    
    if role == '1':
        target_ip = "127.0.0.1"
        threading.Thread(target=server_thread_func, daemon=True).start()
        time.sleep(0.5)
    else:
        # 참가자일 때 IP 입력받음
        target_ip = input("방장 IP 주소 입력: ").strip()
        if not target_ip: target_ip = "127.0.0.1"

    # 3. 서버 접속
    try:
        sock = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
        sock.setsockopt(socket.IPPROTO_TCP, socket.TCP_NODELAY, 1)
        sock.connect((target_ip, SERVER_PORT))
        print(f"✅ 서버({target_ip}) 접속 완료")
    except Exception as e:
        print(f"❌ 서버 접속 실패: {e}")
        input("엔터 키를 누르면 종료합니다...")
        sys.exit()

    t1 = threading.Thread(target=handle_serial_to_socket, args=(ser, sock), daemon=True)
    t2 = threading.Thread(target=handle_socket_to_serial, args=(sock, ser), daemon=True)
    t1.start()
    t2.start()

    try:
        while True: time.sleep(1)
    except KeyboardInterrupt:
        sys.exit()