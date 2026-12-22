"""Throwaway servers for test-install-tools.sh: HTTPS on <dir>/www, and HTTP behind /redirect/."""
import functools, http.server, ssl, sys, threading

work = sys.argv[1]


class Handler(http.server.SimpleHTTPRequestHandler):
    def do_GET(self):
        if not self.path.startswith("/redirect/"):
            return super().do_GET()
        self.send_response(302)
        # The target serves valid archives: only the protocol can make the install fail.
        self.send_header("Location", f"http://127.0.0.1:{plain.server_port}/good/{self.path[10:]}")
        self.end_headers()


def serve():
    return http.server.ThreadingHTTPServer(("127.0.0.1", 0), functools.partial(Handler, directory=f"{work}/www"))


plain, secure = serve(), serve()
context = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
context.load_cert_chain(f"{work}/cert.pem", f"{work}/key.pem")
secure.socket = context.wrap_socket(secure.socket, server_side=True)
threading.Thread(target=plain.serve_forever, daemon=True).start()
print(secure.server_port, flush=True)
secure.serve_forever()
