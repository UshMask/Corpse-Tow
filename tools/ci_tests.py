"""Deterministic Lua/Python regression set for GitHub Actions.

Runs only tests that use the real modules with the isolated lupa Lua 5.1 fixture.
It does not launch Project Zomboid, the Java bridge or a network, so native
validators remain a separate local release check.
"""
import os
import sys
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
MODULES = (
    'test_body_wear',
    'test_link_graph',
    'test_graph_deletion',
    'test_link_service',
    'test_link_runtime',
    'test_vehicle_transport',
    'test_link_menu_focus',
    'test_cursor_routing',
    'test_feedback',
    'test_link_actions',
    'test_link_extension',
    'test_train_menu',
    'test_vehicle_load',
    'test_shared_rope',
    'test_equipment',
    'test_save_jobs',
    'test_save_queue',
    'test_mp_budget',
    'test_mp_test_stand',
    'test_idle_runtime',
    'test_link_multiplayer',
    'test_link_performance',
    'test_diagnostics',
)


def main():
    os.chdir(ROOT)
    sys.path.insert(0, str(ROOT / 'tests'))
    suite = unittest.defaultTestLoader.loadTestsFromNames(MODULES)
    result = unittest.TextTestRunner(verbosity=2).run(suite)
    return 0 if result.wasSuccessful() else 1


if __name__ == '__main__':
    raise SystemExit(main())
