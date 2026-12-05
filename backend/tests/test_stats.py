import os
import tempfile
import unittest
from concurrent.futures import ThreadPoolExecutor
from unittest.mock import patch
from backend.app import visitor_count, ApiError


class StatsTests(unittest.TestCase):
    def test_persistent_deduplicated_count(self):
        with tempfile.TemporaryDirectory() as directory:
            with patch('backend.app.STATS_DB', os.path.join(directory, 'stats.sqlite3')):
                self.assertEqual(visitor_count()['visitors'], 0)
                identifier = 'aaaaaaaa-aaaa-4aaa-aaaa-aaaaaaaaaaaa'
                with ThreadPoolExecutor(max_workers=4) as pool:
                    list(pool.map(visitor_count, [identifier] * 8))
                self.assertEqual(visitor_count()['visitors'], 1)
                self.assertEqual(visitor_count('bbbbbbbb-bbbb-4bbb-bbbb-bbbbbbbbbbbb')['visitors'], 2)
                with self.assertRaises(ApiError):
                    visitor_count('invalid')
                self.assertEqual(visitor_count()['visitors'], 2)
