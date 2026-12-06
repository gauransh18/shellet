#!/usr/bin/env python3
"""A tiny TCP relay so a check can cut the network mid-session on purpose.
  tcp-relay.py <listen-port> <target-host> <target-port>
Kill it (SIGTERM) and every connection through it drops at once, like a network loss."""
import socket, sys, threading

listen, host, port = int(sys.argv[1]), sys.argv[2], int(sys.argv[3])

def pump(src, dst):
    try:
        while data := src.recv(65536):
            dst.sendall(data)
    except OSError:
        pass
    finally:
        for s in (src, dst):
            try: s.close()
            except OSError: pass

server = socket.socket(); server.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
server.bind(("127.0.0.1", listen)); server.listen()
print(f"relay 127.0.0.1:{listen} -> target", flush=True)
while True:
    client, _ = server.accept()
    upstream = socket.create_connection((host, port))
    threading.Thread(target=pump, args=(client, upstream), daemon=True).start()
    threading.Thread(target=pump, args=(upstream, client), daemon=True).start()
