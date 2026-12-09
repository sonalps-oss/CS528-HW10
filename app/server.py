#!/usr/bin/env python3
"""CS528 HW10: GCS, Cloud SQL, Pub/Sub and load balancing."""

import json
import os
import socket
from datetime import datetime, timezone
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import urlsplit, unquote, parse_qs

import pycountry
from google.cloud import storage, logging as cloud_logging, pubsub_v1
from google.api_core.exceptions import NotFound
from sqlalchemy import text

from db import engine
from setup_schema import main as initialize_schema

PROJECT = os.environ['PROJECT_ID']
BUCKET = os.environ['BUCKET']
TOPIC = os.environ.get('TOPIC', 'hw10-forbidden')
PORT = int(os.environ.get('PORT', '8080'))
ZONE = os.environ.get('ZONE', 'unknown')
SERVER = socket.gethostname()

GCS = storage.Client(project=PROJECT)
LOGGER = cloud_logging.Client(project=PROJECT).logger('hw10-http')
PUBLISHER = pubsub_v1.PublisherClient()
TOPIC_PATH = PUBLISHER.topic_path(PROJECT, TOPIC)
SQL = engine()

BANNED_CODES = {
    'KP', 'IR', 'CU', 'MM', 'IQ',
    'LY', 'SD', 'ZW', 'SY'
}

BANNED_ALIASES = {
    'north korea': 'KP',
    'iran': 'IR',
    'cuba': 'CU',
    'myanmar': 'MM',
    'burma': 'MM',
    'iraq': 'IQ',
    'libya': 'LY',
    'sudan': 'SD',
    'zimbabwe': 'ZW',
    'syria': 'SY'
}


def banned(country):
    country = (country or '').strip()

    if country.upper() in BANNED_CODES:
        return True

    if BANNED_ALIASES.get(country.lower()) in BANNED_CODES:
        return True

    try:
        return pycountry.countries.lookup(country).alpha_2 in BANNED_CODES
    except LookupError:
        return False


def parse_time(value):
    if value:
        try:
            result = datetime.fromisoformat(
                value.strip().replace('Z', '+00:00')
            )
            if result.tzinfo:
                result = result.astimezone(timezone.utc)
            return result.replace(tzinfo=None)
        except ValueError:
            pass

    return datetime.now(timezone.utc).replace(tzinfo=None)


def normalize_file(raw):
    path = unquote(urlsplit(raw).path).strip().lstrip('/')

    prefix = BUCKET + '/'
    if path.startswith(prefix):
        path = path[len(prefix):]

    if (
        not path.startswith('graph_data/')
        or '..' in path.split('/')
        or not path.endswith('.html')
    ):
        raise ValueError('Invalid file path')

    return path


def record_request(row):
    with SQL.begin() as conn:
        conn.execute(text("""
            INSERT INTO requests (
                request_time, country, client_ip,
                gender, age_group, income_group,
                is_banned, requested_file, http_status
            )
            VALUES (
                :request_time, :country, :client_ip,
                :gender, :age_group, :income_group,
                :is_banned, :requested_file, :http_status
            )
        """), row)

        if row['http_status'] != 200:
            conn.execute(text("""
                INSERT INTO request_errors (
                    request_time, requested_file, error_code
                )
                VALUES (
                    :request_time, :requested_file, :http_status
                )
            """), row)


class Handler(BaseHTTPRequestHandler):

    protocol_version = 'HTTP/1.1'

    def response(self, status, payload=b'',
                 content_type='text/plain; charset=utf-8'):

        self.send_response(status)
        self.send_header('Content-Type', content_type)
        self.send_header('Content-Length', str(len(payload)))
        self.send_header('X-Backend-Server', SERVER)
        self.send_header('X-Server-Zone', ZONE)
        self.send_header('Connection', 'close')
        self.end_headers()

        self.close_connection = True

        if payload and self.command != 'HEAD':
            self.wfile.write(payload)

    def event(self, severity, reason, **fields):
        payload = {
            'reason': reason,
            'method': self.command,
            'path': self.path,
            'remote_addr': self.client_address[0],
            'server': SERVER,
            'zone': ZONE,
            **fields
        }

        try:
            LOGGER.log_struct(payload, severity=severity)
        except Exception as exc:
            print('Cloud Logging failure:', repr(exc), flush=True)

    def request_row(self):
        country = self.headers.get(
            'X-country',
            self.headers.get('X-Country-Code', '')
        )

        return {
            'request_time': parse_time(
                self.headers.get('X-time')
            ),
            'country': country,
            'client_ip': self.headers.get(
                'X-client-IP', self.client_address[0]
            ),
            'gender': self.headers.get('X-gender'),
            'age_group': self.headers.get('X-age'),
            'income_group': self.headers.get('X-income'),
            'is_banned': banned(country),
            'requested_file': unquote(urlsplit(self.path).path),
            'http_status': 500
        }

    def filename(self):
        if self.command == 'GET':
            return normalize_file(self.path)

        length = int(self.headers.get('Content-Length', '0'))

        if length < 0 or length > 8192:
            raise ValueError('Invalid payload length')

        payload = self.rfile.read(length).decode('utf-8')

        ctype = self.headers.get(
            'Content-Type', ''
        ).split(';')[0]

        if ctype == 'application/json':
            data = json.loads(payload)
            if not isinstance(data, dict):
                raise ValueError('Invalid JSON payload')
            raw = str(
                data.get('file')
                or data.get('filename')
                or data.get('path')
                or ''
            )
        elif ctype == 'application/x-www-form-urlencoded':
            raw = parse_qs(payload).get('file', [''])[0]
        else:
            raw = payload.strip()

        return normalize_file(raw)

    def finish_request(self, row, status, body,
                       ctype='text/plain; charset=utf-8'):

        row['http_status'] = status

        try:
            record_request(row)
        except Exception as exc:
            self.event(
                'ERROR', 'database_log_failure',
                error=str(exc)
            )
            status = 500
            body = b'Database logging failure\n'
            ctype = 'text/plain; charset=utf-8'

        try:
            self.response(status, body, ctype)
        except (BrokenPipeError, ConnectionResetError):
            print('Client disconnected', flush=True)

    def serve(self):

        # Health probes must not enter the request tables.
        if (
            self.command == 'GET'
            and urlsplit(self.path).path == '/health'
        ):
            self.response(200, b'OK\n')
            return

        row = self.request_row()

        if row['is_banned']:
            try:
                row['requested_file'] = self.filename()
            except (ValueError, UnicodeError):
                pass

            self.event(
                'CRITICAL',
                'forbidden_country',
                country=row['country'],
                http_status=400
            )

            event = {
                'country': row['country'],
                'ip': row['client_ip'],
                'method': self.command,
                'path': row['requested_file'],
                'server': SERVER,
                'zone': ZONE
            }

            try:
                PUBLISHER.publish(
                    TOPIC_PATH,
                    json.dumps(event).encode('utf-8')
                ).result(timeout=10)

            except Exception as exc:
                self.event(
                    'ERROR', 'publish_failed',
                    error=str(exc)
                )

            self.finish_request(
                row, 400,
                b'Permission denied: forbidden country\n'
            )
            return

        try:
            filename = self.filename()
            row['requested_file'] = filename

            body = GCS.bucket(BUCKET).blob(
                filename
            ).download_as_bytes()

            status = 200
            ctype = 'application/octet-stream'

        except (NotFound, ValueError, UnicodeError) as exc:
            status = 404
            body = b'File not found\n'
            ctype = 'text/plain; charset=utf-8'

            self.event(
                'WARNING', 'file_not_found',
                error=str(exc),
                http_status=404
            )

        except Exception as exc:
            status = 500
            body = b'Internal server error\n'
            ctype = 'text/plain; charset=utf-8'

            self.event(
                'ERROR', 'server_failure',
                error=str(exc),
                http_status=500
            )

        self.finish_request(row, status, body, ctype)

    def unsupported(self):
        row = self.request_row()

        self.event(
            'ERROR', 'unsupported_method',
            http_status=501
        )

        self.finish_request(
            row, 501,
            b'Method not implemented\n'
        )

    do_GET = serve
    do_POST = serve

    do_PUT = unsupported
    do_DELETE = unsupported
    do_HEAD = unsupported
    do_CONNECT = unsupported
    do_OPTIONS = unsupported
    do_TRACE = unsupported
    do_PATCH = unsupported


if __name__ == '__main__':

    # Initialize missing tables before accepting traffic.
    initialize_schema()

    print(
        f'HW10 server={SERVER} zone={ZONE} '
        f'port={PORT} bucket={BUCKET}',
        flush=True
    )

    ThreadingHTTPServer(
        ('0.0.0.0', PORT), Handler
    ).serve_forever()
