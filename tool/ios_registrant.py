"""Build the iOS Runner registrant without modifying Flutter's generated source."""

from pathlib import Path
import sys


_IMPORT = """#if __has_include(<integration_test/IntegrationTestPlugin.h>)
#import <integration_test/IntegrationTestPlugin.h>
#else
@import integration_test;
#endif
"""
_REGISTER = '  [IntegrationTestPlugin registerWithRegistrar:[registry registrarForPlugin:@"IntegrationTestPlugin"]];\n'


def _registrant(source: str, configuration: str) -> str:
    if configuration == "Debug":
        return source
    if configuration not in {"Profile", "Release"}:
        raise ValueError(f"Unknown iOS build configuration: {configuration}")
    filtered = source.replace(_IMPORT, "").replace(_REGISTER, "")
    if "integration_test" in filtered or "IntegrationTestPlugin" in filtered:
        raise ValueError("Unexpected Flutter test registration. Review the generated iOS source.")
    return filtered


def _main() -> None:
    config, source, output = sys.argv[1:]
    target = Path(output)
    if target.resolve() == Path(source).resolve():
        raise ValueError("Expected a separate derived file")
    content = _registrant(Path(source).read_text(), config)
    if not target.exists() or target.read_text() != content:
        target.write_text(content)


if __name__ == "__main__":
    _main()
