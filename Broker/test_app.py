import unittest
from urllib.parse import parse_qs
from app import token_form, REDIRECT_URI


class BrokerTests(unittest.TestCase):
    def test_registered_redirect(self):
        grant = {"grant_type": "authorization_code", "code": "test code", "code_verifier": "proof"}
        result = parse_qs(token_form(grant, "client", "secret").decode())
        self.assertEqual(result["code"], ["test code"])
        self.assertEqual(result["redirect_uri"], [REDIRECT_URI])

    def test_rejects_redirect_override(self):
        with self.assertRaises(ValueError):
            token_form({"grant_type": "refresh_token", "refresh_token": "value", "redirect_uri": "other"}, "id", "secret")

    def test_rejects_client_credentials(self):
        with self.assertRaises(ValueError):
            token_form({"grant_type": "client_credentials"}, "id", "secret")
