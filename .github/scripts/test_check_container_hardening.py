"""Tests of check_container_hardening.py: no-new-privileges on every compose
service outside the listed exceptions (Lint workflow: python -I -m unittest
discover -s .github/scripts -p 'test_*.py')."""

import tempfile
import unittest
from pathlib import Path

import check_container_hardening as hardening

TEMPLATE = """---
services:
  app:
    image: example/app:1@sha256:abc
    security_opt:
      - no-new-privileges:true
  # no-new-privileges:true dans un commentaire ne compte pas
  worker:
    # - no-new-privileges:true
    image: "{{ worker_image }}"
{% if keycloak_enabled %}
  keycloak:
    image: example/kc:1
    security_opt: ["no-new-privileges:true"]
{% endif %}
  disabled:
    security_opt:
      - no-new-privileges:false

networks:
  app:
    internal: true
  {{ prefix }}:
    external: true
volumes:
  data:
"""


class ServicesTest(unittest.TestCase):
    def test_reads_each_service_through_jinja(self):
        self.assertEqual(
            hardening.services(TEMPLATE),
            [("app", True), ("worker", False), ("keycloak", True), ("disabled", False)],
        )

    def test_a_key_outside_services_is_no_service(self):
        found = hardening.services("networks:\n  app:\n    internal: true\n")
        self.assertEqual(found, [])

    def test_jinja_in_column_0_does_not_close_services(self):
        for line in ("{# note #}", "{{ extra }}", "{% if a"):
            text = f"services:\n  a:\n    image: x\n{line}\n  b:\n    image: y\n"
            self.assertEqual(
                [name for name, _ in hardening.services(text)], ["a", "b"], line
            )

    def test_comment_after_services_key(self):
        text = "services: # les apps\n  a:\n    image: x\n"
        self.assertEqual(hardening.services(text), [("a", False)])

    def test_option_outside_security_opt_does_not_count(self):
        for line in (
            "image: x # hors cap_drop, no-new-privileges:true plus tard",
            'command: ["no-new-privileges:true"]',
            "command:\n      - no-new-privileges:true",
        ):
            text = f"services:\n  a:\n    {line}\n"
            self.assertEqual(hardening.services(text), [("a", False)], line)

    def test_flow_form_after_another_option(self):
        text = 'services:\n  a:\n    security_opt: ["x:y", "no-new-privileges:true"]\n'
        self.assertEqual(hardening.services(text), [("a", True)])

    def test_key_with_anchor_or_jinja_starts_a_service(self):
        text = (
            "services:\n  a: &a\n    security_opt:\n      - no-new-privileges:true\n"
            "  {{ prefix }}-b:\n    image: x\n"
        )
        self.assertEqual(
            hardening.services(text), [("a", True), ("{{ prefix }}-b", False)]
        )


class CheckTest(unittest.TestCase):
    def test_clean(self):
        found = {("a", "x"): True, ("b", "y"): False}
        self.assertEqual(hardening.check(found, {"b": ("raison", ["y"])}), [])

    def test_unlisted_service_without_the_option_fails(self):
        errors = hardening.check({("a", "x"): False}, {})
        self.assertEqual(len(errors), 1)
        self.assertIn("a/x", errors[0])

    def test_listed_service_with_the_option_fails(self):
        errors = hardening.check({("a", "x"): True}, {"a": ("raison", ["x"])})
        self.assertEqual(len(errors), 1)
        self.assertIn("EXCEPTIONS", errors[0])

    def test_exception_without_a_reason_fails(self):
        errors = hardening.check({("a", "x"): False}, {"a": (" ", ["x"])})
        self.assertEqual(len(errors), 1)
        self.assertIn("sans raison", errors[0])

    def test_listed_service_that_is_gone_fails(self):
        errors = hardening.check({}, {"a": ("raison", ["x"])})
        self.assertEqual(len(errors), 1)
        self.assertIn("absent", errors[0])


RISKY = """services:
  a:
    privileged: true
    network_mode: host
    pid: "host"
    devices:
      - /dev/dri:/dev/dri
    cap_add:
      - NET_ADMIN
      - CAP_CHOWN
      - SETUID
    volumes:
      - /var/run/docker.sock:/var/run/docker.sock:ro
      - /data:/data
    security_opt:
      - no-new-privileges:true
      - seccomp=unconfined
  b:
    network_mode: service:a
    privileged: false
    cap_add: [SYS_RAWIO, KILL]
    devices: ["/dev/net/tun:/dev/net/tun"]
    volumes:
      - /run/socket-proxy:/run/socket-proxy
    security_opt: ["apparmor:unconfined"]
  c:
    devices:
      - {{ device.path }}
"""


class FeaturesTest(unittest.TestCase):
    def test_reads_every_risky_feature(self):
        self.assertEqual(
            hardening.features(RISKY),
            [
                (
                    "a",
                    {
                        "privileged",
                        "network_mode: host",
                        "pid: host",
                        "device: /dev/dri",
                        "cap_add: NET_ADMIN",
                        "docker.sock",
                        "security_opt: seccomp=unconfined",
                    },
                ),
                (
                    "b",
                    {
                        "cap_add: SYS_RAWIO",
                        "device: /dev/net/tun",
                        "security_opt: apparmor:unconfined",
                    },
                ),
                ("c", {"device: {{ device.path }}"}),
            ],
        )

    def test_other_ways_to_write_a_privilege_are_read_too(self):
        cases = {
            "    volumes:\n    - /var/run/docker.sock:/s\n": {"docker.sock"},
            "    volumes:\n      - type: bind\n        source: /var/run/docker.sock\n": {"docker.sock"},
            "    volumes:\n      - {{ s | default('/var/run/docker.sock') }}:/s\n": {"docker.sock"},
            "    volumes:\n      - /var/run:/var/run\n": {"docker.sock"},
            "    volumes: [\n      /var/run/docker.sock:/s ]\n": {"docker.sock"},
            "    cap_add:\n    - NET_ADMIN\n": {"cap_add: NET_ADMIN"},
            "    cap_add: [\n": {"cap_add: ["},
            "    devices:\n      - {{ d | default('/dev/dri') }}\n": {"devices: - {{ d | default('/dev/dri') }}"},
            "    environment:\n      - S=unix:///run/socket-proxy/docker.sock\n": set(),
            "    volumes:\n      - /run/app:/run/app\n": set(),
            "    volumes:\n      - type: bind\n        source: /\n        target: /host\n": {"docker.sock"},
            "    volumes: [\n      /var/run:/x ]\n": {"docker.sock"},
            "    volumes:\n        - /:/host:ro\n": {"docker.sock"},
            "    security_opt: [\n      seccomp:unconfined ]\n": {"security_opt: seccomp:unconfined"},
            "    security_opt:\n        - apparmor=unconfined\n": {"security_opt: apparmor=unconfined"},
            # La cible d'un montage et l'adresse d'une prise filtrée ne donnent aucun accès.
            "    volumes:\n      - /run/socket-proxy/docker.sock:/var/run/docker.sock\n": set(),
            "    environment:\n      DOCKER_HOST: unix:///var/run/docker.sock\n": set(),
            "    volumes:\n      - \"{{ base }}/run:/run\"\n      - ./var/run:/x\n": set(),
        }
        for body, expected in cases.items():
            with self.subTest(body=body):
                self.assertEqual(hardening.features(f"services:\n  a:\n{body}"), [("a", expected)])

    def test_a_privilege_in_an_anchor_fails(self):
        text = "x-a: &a\n  privileged: true\n  volumes:\n    - /var/run/docker.sock:/s\nservices:\n  a:\n    <<: *a\n"
        found = {}
        for service, risky in hardening.features(text):
            found.setdefault(("r", service), set()).update(risky)
        self.assertEqual(len(hardening.check_features(found, {})), 2)
        for line in ("volumes: ['/var/run:/var/run']", "security_opt: [seccomp:unconfined]"):
            self.assertEqual(len(hardening.features(f"x-a: &a\n  {line}\nservices:\n  a:\n    <<: *a\n")), 2, line)
        harmless = "x-a: &a\n  privileged: false\n  note: y  # /var/run/docker.sock\nservices:\n  a:\n    <<: *a\n"
        self.assertEqual(hardening.features(harmless), [("a", set())])

    def test_check_features(self):
        found = {("a", "x"): {"docker.sock", "privileged"}}
        errors = hardening.check_features(found, {("a", "x"): {"docker.sock": "raison"}})
        self.assertEqual(len(errors), 1)
        self.assertIn("privileged non listé", errors[0])

    def test_check_features_stale_or_unexplained_entry_fails(self):
        allowed = {("a", "x"): {"docker.sock": " "}, ("b", "y"): {"privileged": "raison"}}
        errors = hardening.check_features({("a", "x"): {"docker.sock"}}, allowed)
        self.assertEqual(len(errors), 2)
        self.assertIn("sans raison", errors[0])
        self.assertIn("absent", errors[1])

    def test_the_repository_passes(self):
        self.assertEqual(
            hardening.check_features(hardening.scan_features(hardening.ROOT), hardening.ALLOWED), []
        )


class TreeTest(unittest.TestCase):
    def test_scan_a_service_read_twice_must_have_the_option_each_time(self):
        hardened = "  x:\n    security_opt:\n      - no-new-privileges:true\n"
        branches = f"services:\n{{% if a %}}\n{hardened}{{% else %}}\n  x:\n    image: a\n"
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            role = root / "ansible/roles/foo/templates/compose.yaml"
            other = root / "compose/foo/compose.yaml"
            for path in (role, other):
                path.parent.mkdir(parents=True)
            role.write_text(branches, encoding="utf-8")
            other.write_text(f"services:\n{hardened}", encoding="utf-8")
            self.assertEqual(hardening.scan(root), ({("foo", "x"): False}, []))

    def test_scan_reports_a_file_with_no_service(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            path = root / "compose/foo/compose.yaml"
            path.parent.mkdir(parents=True)
            path.write_text('"services":\n  x:\n    image: a\n', encoding="utf-8")
            self.assertEqual(
                hardening.scan(root), ({}, [Path("compose/foo/compose.yaml")])
            )

    def test_owner_of_role_and_compose_dir(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            role = root / "ansible/roles/foo/templates/compose.yaml"
            other = root / "compose/bar/compose.yaml"
            for path in (role, other):
                path.parent.mkdir(parents=True)
                path.write_text("services:\n  x:\n    image: a\n", encoding="utf-8")
            self.assertEqual(list(hardening.compose_files(root)), [role, other])
            self.assertEqual(hardening.owner(root, role), "foo")
            self.assertEqual(hardening.owner(root, other), "bar")


if __name__ == "__main__":
    unittest.main()
