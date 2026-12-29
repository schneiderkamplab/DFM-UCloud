"""Regression checks for the iOS Runner build phase."""

import unittest

from ios_registrant import _registrant


class RegistrantTest(unittest.TestCase):
    def test_only_debug_keeps_flutter_test_plugin(self):
        imports = '#import "GeneratedPluginRegistrant.h"\n'
        plugins = '  [OtherPlugin registerWithRegistrar:registry];\n'
        source = imports + """#if __has_include(<integration_test/IntegrationTestPlugin.h>)
#import <integration_test/IntegrationTestPlugin.h>
#else
@import integration_test;
#endif
""" + plugins + '  [IntegrationTestPlugin registerWithRegistrar:[registry registrarForPlugin:@"IntegrationTestPlugin"]];\n'
        self.assertEqual(_registrant(source, "Debug"), source)
        for config in ("Release", "Profile"):
            self.assertEqual(_registrant(source, config), imports + plugins)
            self.assertEqual(_registrant(plugins, config), plugins)

    def test_unrecognized_generated_code_fails_closed(self):
        for source in ("@import integration_test;", "[IntegrationTestPlugin register];"):
            with self.assertRaises(ValueError):
                _registrant(source, "Release")
        with self.assertRaises(ValueError):
            _registrant("", "Other")


if __name__ == "__main__":
    unittest.main()
