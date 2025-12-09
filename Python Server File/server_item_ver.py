import socket
import threading
import serial
import time
import sys

# ================= 설정 =================
SERIAL_PORT = 'COM5'  # 본인 포트에 맞게 수정
BAUD_RATE = 115200
SERVER_PORT = 9999
PACKET_SIZE = 7       # 헤더(1) + 좌표(4) + 방향(1) + 상태(1)
START_PACKET = b'\x55\x00\x00\x00\x00\x00\x00'
# ========================================

clients = [] 
finished_ranking = [] 
lock = threading.Lock()

# 아이템 이름 매핑
ITEM_NAMES = {1: "⚡번개", 2: "❄️얼음", 3: "😈악마"}

def relay_data(sender_conn, data):
    try:
        sender_idx = clients.index(sender_conn)
    except ValueError:
        return 

    status_byte = data[6]
    event_type = status_byte & 0x0F 

    # [A] 완주 처리
    if event_type == 0x0F:
        with lock:
            if sender_conn not in finished_ranking:
                finished_ranking.append(sender_conn)
                print(f"[랭킹] {len(finished_ranking)}등 확정! (Player {sender_idx})", flush=True)

        my_rank = finished_ranking.index(sender_conn) + 1
        response_byte = (my_rank << 4) & 0xF0
        
        try:
            sender_conn.sendall(data[:6] + bytes([response_byte]))
        except:
            pass
        return 

    # [B] 아이템 사용 및 일반 이동 중계
    if event_type in [1, 2, 3]:
        # 서버 로그: 누가 무슨 아이템을 썼는지 출력
        item_name = ITEM_NAMES.get(event_type, "Unknown")
        print(f"💣 [아이템 발동] Player {sender_idx}님이 [{item_name}] 공격 시전!", flush=True)

    payload = data[1:] 
    with lock:
        for i, receiver in enumerate(clients):
            if receiver == sender_conn: continue

            diff = (sender_idx - i) % 4
            new_header = b'\xAA'
            if diff == 1:   new_header = b'\xB1'
            elif diff == 2: new_header = b'\xB2'
            elif diff == 3: new_header = b'\xB3'

            try:
                receiver.sendall(new_header + payload)
            except:
                pass

def broadcast_start():
    with lock:
        print("\n" + "="*50, flush=True)
        print(f"🎮 게임 시작 신호 전송! (총 {len(clients)}명)", flush=True)
        print("="*50 + "\n", flush=True)
        for client in clients:
            try:
                client.sendall(START_PACKET)
            except:
                pass

def server_thread_func():
    server = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
    server.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    server.bind(('0.0.0.0', SERVER_PORT))
    server.listen(4)

    print(f"\n[서버] 방 개설 완료 (Port: {SERVER_PORT})", flush=True)
    print(">>> 플레이어가 다 모이면 [Enter]를 눌러 시작하세요! <<<", flush=True)
    
    def input_monitor():
        while True:
            sys.stdin.readline()
            broadcast_start()
    
    t_input = threading.Thread(target=input_monitor, daemon=True)
    t_input.start()

    while True:
        conn, addr = server.accept()
        conn.setsockopt(socket.IPPROTO_TCP, socket.TCP_NODELAY, 1)
        
        with lock:
            if len(clients) < 4:
                clients.append(conn)
                print(f"\n[접속] 플레이어 입장! ({addr[0]})", flush=True)
                print(f"[현황] 현재 접속자: {len(clients)} / 4 명", flush=True)
                
                if len(clients) == 4:
                    print("🎉 풀방입니다! 엔터를 눌러 시작하세요.", flush=True)

                def client_handler(c, a):
                    while True:
                        try:
                            data = b''
                            while len(data) < PACKET_SIZE:
                                chunk = c.recv(PACKET_SIZE - len(data))
                                if not chunk: raise Exception
                                data += chunk
                            
                            if data[0] == 0xAA: 
                                relay_data(c, data)
                        except:
                            with lock:
                                if c in clients: 
                                    clients.remove(c)
                                    if c in finished_ranking:
                                        finished_ranking.remove(c)
                                    print(f"\n[퇴장] 플레이어 나감 - 남은 인원: {len(clients)}명", flush=True)
                            c.close()
                            break
                
                threading.Thread(target=client_handler, args=(conn, addr), daemon=True).start()
            else:
                print(f"[거절] 방이 꽉 찼습니다.", flush=True)
                conn.close()

# -------------------------------------------------------------------
# [2] 클라이언트 로직
# -------------------------------------------------------------------
def handle_serial_to_socket(ser, sock):
    while True:
        try:
            if ser.read(1) == b'\xAA':
                data = ser.read(6) 
                if len(data) == 6:
                    sock.sendall(b'\xAA' + data)
        except:
            break

def handle_socket_to_serial(sock, ser):
    while True:
        try:
            data = b''
            while len(data) < PACKET_SIZE:
                chunk = sock.recv(PACKET_SIZE - len(data))
                if not chunk: return
                data += chunk
            
            header = data[0]
            if header in [0xAA, 0x55, 0xB1, 0xB2, 0xB3]:
                ser.write(data)
                
                # 로그 출력용 로직
                if header == 0x55:
                    print("\n" + "!"*40, flush=True)
                    print("🏁 GO! 게임 시작 신호 수신!", flush=True)
                    print("!"*40 + "\n", flush=True)
                
                # 상대방이 아이템 썼을 때(B1, B2, B3) 클라이언트 로그 출력
                elif header in [0xB1, 0xB2, 0xB3]:
                    status = data[6]
                    attack_type = status & 0x0F
                    if attack_type in [1, 2, 3]:
                        item_name = ITEM_NAMES.get(attack_type, "Unknown")
                        # 0xB1 -> Player 2, 0xB2 -> Player 3...
                        enemy_num = header - 0xB0 + 1 
                        print(f"💥 [피격 경고] 적(P{enemy_num})이 [{item_name}] 사용! 으악!", flush=True)

        except Exception as e:
            print(f"연결 끊김: {e}", flush=True)
            break

# -------------------------------------------------------------------
# [3] 메인 실행부
# -------------------------------------------------------------------
if __name__ == "__main__":
    print("\n=== 4인 카트라이더 통합 런처 (v3.0 w/ Logs) ===", flush=True)
    
    try:
        ser = serial.Serial(SERIAL_PORT, BAUD_RATE, timeout=1)
        print(f"✅ FPGA 연결 성공 ({SERIAL_PORT})", flush=True)
    except Exception as e:
        print(f"❌ FPGA 연결 실패: {e}", flush=True)
        sys.exit()

    print("1. 방장 (서버 + 플레이어)")
    print("2. 참가자 (플레이어)")
    role = input("선택 (1/2): ")

    target_ip = ""
    
    if role == '1':
        t_server = threading.Thread(target=server_thread_func, daemon=True)
        t_server.start()
        time.sleep(0.5) 
        target_ip = "127.0.0.1" 
    else:
        target_ip = input("방장의 IP 주소: ")

    try:
        sock = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
        sock.setsockopt(socket.IPPROTO_TCP, socket.TCP_NODELAY, 1)
        sock.connect((target_ip, SERVER_PORT))
        print(f"✅ 서버 접속 성공!", flush=True)
    except Exception as e:
        print(f"❌ 접속 실패: {e}", flush=True)
        sys.exit()

    t1 = threading.Thread(target=handle_serial_to_socket, args=(ser, sock), daemon=True)
    t2 = threading.Thread(target=handle_socket_to_serial, args=(sock, ser), daemon=True)
    t1.start()
    t2.start()

    try:
        while True: time.sleep(1)
    except KeyboardInterrupt:
        sys.exit()