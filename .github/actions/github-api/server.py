"""A small stand-in for GitHub's API, with what `gh release create` and the actions' scripts use.

It keeps releases and tags in memory, and writes each request to a log. POST /_state sets the state, GET /_state returns it.
Usage: server.py <port> <log file>
"""
import json
import re
import sys
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

PUBLISHED_AT = '2026-12-24T01:02:03Z'
state = {}


class GitHub(BaseHTTPRequestHandler):
    protocol_version = 'HTTP/1.1'

    def log_message(self, *args):
        pass

    def respond(self, status, body=None):
        data = b'' if body is None else body.encode() if isinstance(body, str) else json.dumps(body).encode()
        self.send_response(status)
        self.send_header('Content-Type', 'text/html' if isinstance(body, str) else 'application/json')
        self.send_header('Content-Length', str(len(data)))
        self.end_headers()
        if self.command != 'HEAD':
            self.wfile.write(data)

    def handle_request(self):
        global state
        data = self.rfile.read(int(self.headers.get('Content-Length') or 0))
        body = json.loads(data) if data and 'json' in self.headers.get('Content-Type', '') else {}

        if self.path == '/_state':
            if self.command == 'POST':
                state = {'releases': [], 'tags': {}, 'refuse_uploads': False, **body}
            return self.respond(200, state)

        with open(sys.argv[2], 'a') as log:
            log.write(f'{self.command} {self.path} {json.dumps(body) if body else ""}'.strip() + '\n')

        if self.path == '/markdown':
            return self.respond(200, f'<p>{body["text"]}</p>')

        path = re.sub(r'^/repos/[^/]+/[^/]+/', '', self.path)
        releases, tags = state['releases'], state['tags']

        if match := re.fullmatch(r'git/matching-refs/tags/(.+)', path):
            return self.respond(200, [{'ref': f'refs/tags/{tag}'} for tag in tags if tag.startswith(match[1])])

        if match := re.fullmatch(r'commits/(.+)', path):
            return self.respond(200, {'sha': tags[match[1]]})

        if path.startswith('releases?'):
            return self.respond(200, releases)

        if match := re.fullmatch(r'releases/tags/(.+)', path):
            found = [release for release in releases if release['tag_name'] == match[1] and not release['draft']]
            return self.respond(200, found[0]) if found else self.respond(404, {'message': 'Not Found'})

        if path == 'releases' and self.command == 'POST':
            url = f'http://{self.headers["Host"]}{self.path}/{len(releases) + 1}'
            release = {
                'id': len(releases) + 1,
                'assets': [],
                'body': 'Generated notes' if body.get('generate_release_notes') else body.get('body', ''),
                'draft': body['draft'],
                'html_url': f'http://github.localhost/release/{body["tag_name"]}',
                'prerelease': body['prerelease'],
                'tag_name': body['tag_name'],
                'target_commitish': body['target_commitish'],
                'upload_url': url + '/assets{?name,label}',
                'url': url,
            }
            releases.insert(0, release)
            return self.respond(201, self.publish(release))

        if match := re.fullmatch(r'releases/(\d+)(/assets\?.*name=([^&]+).*)?', path):
            release = next(release for release in releases if release['id'] == int(match[1]))
            if match[2]:
                if state['refuse_uploads']:
                    return self.respond(422, {'message': 'Refused'})
                release['assets'].append({'name': match[3]})
                return self.respond(201, release['assets'][-1])
            if self.command == 'DELETE':
                releases.remove(release)
                return self.respond(204)
            release.update(body)
            return self.respond(200, self.publish(release))

        return self.respond(404, {'message': 'Not Found'})

    @staticmethod
    def publish(release):
        """GitHub makes the tag when the release is published, not for a draft."""
        if not release['draft']:
            release['published_at'] = PUBLISHED_AT
            state['tags'].setdefault(release['tag_name'], release['target_commitish'])
        return release

    do_DELETE = do_GET = do_HEAD = do_PATCH = do_POST = handle_request


ThreadingHTTPServer(('127.0.0.1', int(sys.argv[1])), GitHub).serve_forever()
