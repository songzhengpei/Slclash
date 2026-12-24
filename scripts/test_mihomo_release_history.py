"""Exercise the upgrade scanner on every stable step since the FlClash fork."""
import os
import unittest

import mihomo_upgrade_review as review


class ReleaseHistory(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        tags = set(review.git("tag", "--list", "v1.19.*").splitlines())
        missing = {f"v1.19.{n}" for n in range(25, 36)} - tags
        if missing:
            message = "Mihomo release tags unavailable: " + ", ".join(sorted(missing))
            if os.environ.get("REQUIRE_MIHOMO_HISTORY") == "1":
                raise AssertionError(message)
            raise unittest.SkipTest(message)

    def test_fields_by_release(self):
        def fields(tag, path):
            if not review.git("ls-tree", "--name-only", tag, "--", path).strip():
                return set()
            source = review.git("show", f"{tag}:{path}")
            return {(kind, key) for _, kind, key in review.fields(source)}

        cases = [
            (26, "adapter/outbound/openvpn.go", "proxy", "comp-lzo"),
            (27, "adapter/provider/parser.go", "provider", "age-secret-key"),
            (27, "rules/provider/parse.go", "provider", "path-in-bundle"),
            (27, "adapter/outboundgroup/parser.go", "group", "empty-fallback"),
            (28, "adapter/outboundgroup/selector.go", "group", "default-selected"),
            (28, "config/config.go", "yaml", "fallback-lazy-query"),
            (29, "adapter/provider/override.go", "provider", "override-expr"),
            (29, "adapter/outbound/openvpn.go", "proxy", "tls-crypt-v2"),
            (30, "adapter/outbound/wireguard.go", "proxy", "header-protection-key"),
            (30, "listener/config/shadowquic.go", "yaml", "-quic-version-probe"),
            (31, "adapter/outbound/zerotier.go", "proxy", "identity-secret"),
            (32, "adapter/outboundgroup/loadbalance.go", "group", "hash-key"),
            (33, "config/config.go", "yaml", "dns-mode"),
            (34, "listener/config/shadowsocks.go", "yaml", "users"),
            (35, "adapter/outbound/snell.go", "proxy", "userkey"),
            (35, "config/config.go", "yaml", "fake-ip-disable-mapping"),
        ]
        for number, path, kind, key in cases:
            with self.subTest(release=number, key=key):
                old = fields(f"v1.19.{number - 1}", path)
                new = fields(f"v1.19.{number}", path)
                delta = old - new if key.startswith("-") else new - old
                self.assertIn((kind, key.lstrip("-")), delta)

    def test_behavior_changes_without_a_new_field(self):
        for number, token, pattern in [
            (27, "global-client-fingerprint", review.REMOVAL),
            (28, "original Clash /proxies", review.REMOVAL),
            (31, "stack: mips", review.FEATURE),
            (32, "default IP stack", review.FEATURE),
            (34, "Snell version 6", review.FEATURE),
        ]:
            with self.subTest(release=number, token=token):
                subjects = review.git("log", "--format=%s", f"v1.19.{number-1}..v1.19.{number}")
                self.assertTrue(any(token in line and pattern.search(line)
                                    for line in subjects.splitlines()))


if __name__ == "__main__":
    unittest.main()
