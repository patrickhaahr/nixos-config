import json
import sqlite3
import subprocess
import sys
import tempfile
import unittest
from http.client import HTTPConnection
from http.server import HTTPServer
from pathlib import Path
from threading import Thread
from unittest.mock import Mock, patch
from uuid import uuid4

import notify


def fixture():
    return dict(
        config=dict(token="fake", seerrKey="fake", jellyfinKey="fake", account="fake",
                    patrick=dict(requester=101, dm=str(uuid4())),
                    eda=dict(requester=102, dm=str(uuid4()))),
        payload=dict(notification_type="MEDIA_AUTO_APPROVED", request_id="321"),
        request=dict(id=321, status=2, requestedBy=dict(id=101),
                     media=dict(mediaType="movie", tmdbId=987)),
        responses={"/api/v1/movie/987": dict(title="Example")},
    )


class Tests(unittest.TestCase):
    def setUp(self):
        self.data = fixture()
        self.config = self.data["config"]
        self.request = self.data["request"]
        self.payload = self.data["payload"]
        self.mapping = notify.routes(self.config)

    def plan(self):
        return notify.notification(notify.event(self.payload), self.request, self.mapping,
                                   lambda path, **params: self.data["responses"][path])

    def test_cross_routing(self):
        for name, other in [("eda", "patrick"), ("patrick", "eda")]:
            self.request["requestedBy"] = dict(id=self.config[name]["requester"])
            self.payload.update(requestedBy=self.config[other], recipient=self.config[other]["dm"])
            with patch.object(notify, "api", side_effect=[
                self.request, dict(title="Example"), dict(id="notify", result=dict(timestamp=1))
            ]) as api:
                notify.deliver(notify.event(self.payload), "invalid", self.config, self.mapping)
                self.assertEqual(api.call_args_list[0].args[1], "/api/v1/request/321")
                params = json.loads(api.call_args.args[-1])["params"]
                self.assertEqual(params, dict(account="fake", recipient=[self.config[name]["dm"]],
                                               message="Approved: Example"))

    def test_note_to_self_is_owner_only(self):
        self.config["patrick"]["dm"] = "noteToSelf"
        with patch.object(notify, "api", side_effect=[
            self.request, dict(title="Example"), dict(id="notify", result=dict(timestamp=1))
        ]) as api:
            notify.deliver(notify.event(self.payload), "invalid", self.config, notify.routes(self.config))
            params = json.loads(api.call_args.args[-1])["params"]
            self.assertEqual(params, dict(account="fake", noteToSelf=True, message="Approved: Example"))
        self.config["eda"]["dm"] = "noteToSelf"
        with self.assertRaises(ValueError):
            notify.routes(self.config)

    def test_fail_closed(self):
        for user in [True, 101.0, "101", None, 999]:
            self.request["requestedBy"]["id"] = user
            self.assertIsNone(self.plan())
        self.request["requestedBy"]["id"] = 101
        self.request["id"] = 322
        self.assertIsNone(self.plan())
        for field in ("dm", "requester"):
            config = fixture()["config"]
            config["eda"][field] = config["patrick"][field]
            with self.assertRaises(ValueError):
                notify.routes(config)
        with self.assertRaises(ValueError):
            json.loads('{"id":101,"id":102}', object_pairs_hook=notify.unique)

    def test_jellyfin_authorization(self):
        self.request["status"] = 5
        self.config["jellyfinKey"] = "mock-library-key"
        with patch.object(notify, "api", side_effect=[self.request, dict(Items=[])]) as api:
            with self.assertRaises(notify.Retry):
                notify.deliver((321, "ready"), "invalid", self.config, self.mapping)
            self.assertEqual(api.call_args.args[2], {"Authorization": 'MediaBrowser Token="mock-library-key"'})

    def test_ready(self):
        self.payload["notification_type"] = "MEDIA_AVAILABLE"
        with self.assertRaises(notify.Retry):
            self.plan()
        self.request["status"] = 5
        responses = self.data["responses"]
        item = dict(Id=uuid4().hex, Type="Movie", ProviderIds=dict(Tmdb="987"),
                    LocationType="FileSystem", Name="Example")
        responses["/Items"] = dict(Items=[])
        with self.assertRaises(notify.Retry):
            self.plan()
        responses["/Items"]["Items"] = [item]
        self.assertIn("details?id=" + item["Id"], self.plan()[1])
        self.request.update(media=dict(mediaType="tv", tmdbId=987),
                            seasons=[dict(seasonNumber=n, status=5) for n in (1, 2)])
        item["Type"] = "Series"
        episodes = [dict(ParentIndexNumber=1, Type="Episode", LocationType="FileSystem"),
                    dict(ParentIndexNumber=2, Type="Episode", LocationType="Virtual")]
        responses[f'/Shows/{item["Id"]}/Episodes'] = dict(Items=episodes)
        with self.assertRaises(notify.Retry):
            self.plan()
        episodes[1]["LocationType"] = "FileSystem"
        self.request["seasons"][1]["status"] = 2
        with self.assertRaises(notify.Retry):
            self.plan()
        self.request["seasons"][1]["status"] = 5
        self.assertIn("seasons 1, 2", self.plan()[1])

    def test_queue(self):
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / "jobs.db"
            db = notify.database(path)
            send = Mock(side_effect=[notify.Retry, None])
            notify.enqueue(db, notify.event(self.payload), 0)
            notify.process(db, send, 0)
            db.close()
            db = notify.database(path)
            self.payload["notification_type"] = "MEDIA_APPROVED"
            notify.enqueue(db, notify.event(self.payload), 1)
            notify.process(db, send, 29)
            self.assertEqual(send.call_count, 1)
            notify.process(db, send, 30)
            notify.enqueue(db, notify.event(self.payload), 31)
            notify.process(db, send, 32)
            notify.enqueue(db, (321, "ready"), 33)
            notify.process(db, send, 86400)
            self.assertEqual(send.call_count, 2)
            db.close()

    def test_ready_suppresses_late_approval(self):
        db = notify.database(":memory:")
        send = Mock()
        notify.enqueue(db, (321, "ready"), 0)
        notify.process(db, send, 0)
        notify.enqueue(db, (321, "approved"), 1)
        notify.process(db, send, 1)
        send.assert_called_once_with((321, "ready"))
        db.close()

    def test_signal_failure(self):
        with patch.object(notify, "api", side_effect=[
            self.request, dict(title="Example"), dict(id="notify", error=dict(code=-1))
        ]):
            with self.assertRaises(notify.Retry):
                notify.deliver(notify.event(self.payload), "invalid", self.config, self.mapping)

    def test_http(self):
        with HTTPServer(("127.0.0.1", 0), notify.Handler) as server:
            server.auth = b"Bearer fake"
            server.db = sqlite3.connect(":memory:", check_same_thread=False)
            server.db.execute("CREATE TABLE jobs (number, kind, created, due, delay)")
            for token, kind, expected in [("bad", "MEDIA_APPROVED", 401),
                                          ("fake", "MEDIA_PENDING", 204),
                                          ("fake", "MEDIA_APPROVED", 202)]:
                self.payload["notification_type"] = kind
                thread = Thread(target=server.handle_request)
                thread.start()
                client = HTTPConnection(*server.server_address, timeout=5)
                client.request("POST", "/webhook", json.dumps(self.payload),
                               {"Authorization": "Bearer " + token})
                self.assertEqual(client.getresponse().status, expected)
                client.close()
                thread.join()
            self.assertEqual(server.db.execute("SELECT number, kind FROM jobs").fetchall(),
                             [(321, "approved")])
            server.db.close()

    def test_dry_run(self):
        output = subprocess.check_output(
            [sys.executable, notify.__file__, "--dry-run"], input=json.dumps(self.data), text=True)
        self.assertEqual(output, "patrick Approved: Example\n")


if __name__ == "__main__":
    print(json.dumps(fixture()))
