import unittest
from benchmark_ollama import measure


class BenchmarkTests(unittest.TestCase):
    def test_timing(self):
        response = [{"message": {"content": "  "}}, {"message": {"content": "hi"}},
                    {"done": True, "eval_count": 100, "eval_duration": 2000000000, "load_duration": 50000000}]
        result = measure(response, iter([0, 0.25, 2.1]).__next__)
        self.assertEqual(result, dict(ttft_ms=250, total_ms=2100, load_ms=50, tokens_per_second=50))

    def test_empty(self):
        with self.assertRaisesRegex(RuntimeError, "Empty response"):
            measure([{"done": True}])

    def test_truncated(self):
        with self.assertRaisesRegex(RuntimeError, "Missing final"):
            measure([{"message": {"content": "partial"}}])

    def test_error(self):
        with self.assertRaisesRegex(RuntimeError, "returned an error"):
            measure([{"error": "fixture"}])


if __name__ == "__main__":
    unittest.main()
