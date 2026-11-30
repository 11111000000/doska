#!/usr/bin/env python3
"""Заглушка Mattermost для теста входа.

    Настоящий Mattermost в тесте не нужен: нужен разговор по HTTP — обмен
    кода на токен и профиль человека. Заглушка слушает порт, выбранный
    ядром (0), и печатает его в stdout: тест читает оттуда и подставляет
    адрес в DOSKA_MATTERMOST_URL.
"""

import json
from http.server import BaseHTTPRequestHandler, HTTPServer

USER = {
    "id": "mmuser00000000000000000001",
    "username": "mmuser",
    "first_name": "Мария",
    "last_name": "Мариева",
    "nickname": "",
    "position": "",
    "email": "mmuser@example.org",
    "delete_at": 0,
}


class Handler(BaseHTTPRequestHandler):
    def _send(self, code, payload):
        body = json.dumps(payload).encode()
        self.send_response(code)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def do_POST(self):
        if self.path == "/oauth/access_token":
            length = int(self.headers.get("Content-Length", "0"))
            body = self.rfile.read(length).decode()
            # Секрет клиента обязан прийти в теле формы: без него обмен не
            # состоялся бы.
            if "client_secret=" not in body or "code=" not in body:
                self._send(400, {"error": "invalid_request"})
                return
            # Код, который Mattermost не принимает: ответ как у настоящего —
            # код ошибки и описание, а не пустое тело.
            if "code=bad-code" in body:
                self._send(
                    400,
                    {
                        "error": "invalid_grant",
                        "error_description": "код авторизации не принят",
                    },
                )
                return
            self._send(
                200,
                {
                    "access_token": "stub-access-token",
                    "token_type": "bearer",
                    "scope": "openid profile email",
                    "user_id": USER["id"],
                },
            )
            return
        self._send(404, {"error": "not found"})

    def do_GET(self):
        if self.path.startswith("/api/v4/config/client"):
            # Публичный адрес — как Mattermost называет себя снаружи. Он
            # намеренно не совпадает с адресом, на котором слушает
            # заглушка: браузер идёт по публичному, сервер — по своему.
            self._send(200, {"SiteURL": "https://chat.example.org", "Version": "10.11.20"})
            return
        if self.path == "/api/v4/users/me":
            self._send(200, USER)
            return
        self._send(404, {"error": "not found"})

    def log_message(self, *args):
        pass


server = HTTPServer(("127.0.0.1", 0), Handler)
print(server.server_port, flush=True)
server.serve_forever()
