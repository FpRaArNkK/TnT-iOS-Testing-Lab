#!/usr/bin/env python3

from __future__ import annotations

from pathlib import Path
import subprocess
import tempfile
import unittest


SCRIPT = Path(__file__).with_name(
    "run_portfolio_performance_evidence_refresh.sh"
)


class PortfolioPerformanceOrchestrationTests(unittest.TestCase):
    def test_runner_wires_all_five_responsiveness_scenarios_and_memory(self):
        source = SCRIPT.read_text()

        self.assertIn("--comparison cache-runtime", source)
        self.assertIn("--screen trainer-home", source)
        self.assertIn("--screen trainee-home", source)
        self.assertIn("--portfolio-contract", source)
        self.assertIn("trainer-home-responsiveness", source)
        self.assertIn("trainee-home-responsiveness", source)
        self.assertIn("two-screen-responsiveness", source)
        self.assertIn("for screen in trainer-home trainee-home", source)
        self.assertIn('$output_dir/$screen-memory', source)
        self.assertIn("validate_portfolio_performance_cohort.py", source)
        self.assertIn("--cohort-manifest", source)

    def test_dry_run_forces_pilot_sampling(self):
        source = SCRIPT.read_text()

        self.assertIn(
            '[[ "$phase" == "dry-run" ]] && effective_mode="pilot"',
            source,
        )

    def test_rejects_invalid_server_build_before_side_effects(self):
        with tempfile.TemporaryDirectory() as directory:
            result = subprocess.run(
                [
                    "bash",
                    str(SCRIPT),
                    "--server-url",
                    "http://127.0.0.1:1",
                    "--expected-server-build",
                    "invalid",
                    "--device-id",
                    "device",
                    "--app-path",
                    "/missing.app",
                    "--cohort-manifest",
                    "/missing-cohort.json",
                    "--output-dir",
                    str(Path(directory) / "output"),
                ],
                capture_output=True,
                text=True,
            )

        self.assertNotEqual(result.returncode, 0)
        self.assertIn(
            "expected server build must be a lowercase 40-character SHA",
            result.stderr,
        )


if __name__ == "__main__":
    unittest.main()
