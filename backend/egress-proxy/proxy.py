#!/usr/bin/env python3
"""Minimal allowlisted HTTP CONNECT proxy for MIREA HTTPS endpoints."""
import os
import selectors
import socket
import socketserver

HOSTS = {x.strip().lower() for x in os.environ.get('ALLOWED_HOSTS', 'pulse.mirea.ru,sso.mirea.ru').split(',') if x.strip()}
CLIENTS = {x.strip() for x in os.environ.get('ALLOWED_CLIENTS', '127.0.0.1').split(',') if x.strip()}
PORT = int(os.environ.get('PORT', '18081'))


class Proxy(socketserver.BaseRequestHandler):
    def handle(self):
        if self.client_address[0] not in CLIENTS:
            return
        self.request.settimeout(10)
        request = b''
        while b'\r\n\r\n' not in request and len(request) < 8192:
            chunk = self.request.recv(2048)
            if not chunk: return
            request += chunk
        try:
            method, target, _ = request.split(b'\r\n', 1)[0].decode('ascii').split(' ', 2)
            host, port = target.rsplit(':', 1)
            port = int(port); host = host.lower()
        except (ValueError, UnicodeDecodeError):
            return self.request.sendall(b'HTTP/1.1 400 Bad Request\r\nConnection: close\r\n\r\n')
        if method != 'CONNECT' or host not in HOSTS or port != 443:
            return self.request.sendall(b'HTTP/1.1 403 Forbidden\r\nConnection: close\r\n\r\n')
        upstream = None
        for _ in range(2):
            try:
                upstream = socket.create_connection((host, port), timeout=8)
                break
            except OSError:
                continue
        if upstream is None:
            print(f'upstream failed host={host}', flush=True)
            return self.request.sendall(b'HTTP/1.1 502 Bad Gateway\r\nConnection: close\r\n\r\n')
        self.request.sendall(b'HTTP/1.1 200 Connection Established\r\n\r\n')
        self.request.setblocking(False); upstream.setblocking(False)
        selector = selectors.DefaultSelector()
        selector.register(self.request, selectors.EVENT_READ, upstream)
        selector.register(upstream, selectors.EVENT_READ, self.request)
        try:
            while True:
                events = selector.select(timeout=120)
                if not events: break
                for key, _ in events:
                    data = key.fileobj.recv(65536)
                    if not data: return
                    key.data.sendall(data)
        finally:
            selector.close(); upstream.close()


class Server(socketserver.ThreadingMixIn, socketserver.TCPServer):
    allow_reuse_address = True
    daemon_threads = True


if __name__ == '__main__':
    with Server(('0.0.0.0', PORT), Proxy) as server:
        print(f'MIREA egress proxy listening on :{PORT}', flush=True)
        server.serve_forever()
