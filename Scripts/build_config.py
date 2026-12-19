"""Generate a private build header from environment variables; never print values."""
import json
import os
import sys
from pathlib import Path

providers = [
    ('Qiniu qwen', 'QINIU_API_KEY', 'RP_REQUIRE_QINIU', 'RPBuiltinQiniuKey'),
    ('Ant Digital', 'ANTDIGITAL_API_KEY', 'RP_REQUIRE_ANTDIGITAL', 'RPBuiltinAntDigitalKey'),
]
keys = {env: os.environ.get(env, '').strip() for _, env, _, _ in providers}
if os.environ.get('RP_REQUIRE_BUILTIN') == '1' and not any(keys.values()):
    raise SystemExit('Built-in configuration was requested but no key was loaded')
header = ''
for _, env, required, function in providers:
    key = keys[env]
    if any(ch in key for ch in '\r\n'):
        raise SystemExit(f'{env} cannot contain newlines')
    if os.environ.get(required) == '1' and not key:
        raise SystemExit(f'{env} is required for this build')
    header += f'static NSString *{function}(void) {{ return @{json.dumps(key, ensure_ascii=True)}; }}\n'
path = Path(sys.argv[1])
path.parent.mkdir(parents=True, exist_ok=True)
path.write_text(header)
path.chmod(0o600)
for name, env, _, _ in providers:
    print(f'{name} built-in: ' + ('enabled' if keys[env] else 'not configured'))
