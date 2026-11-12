"""Platform ownership shared by native and visual CI planning."""
import fnmatch
import json

PLATFORMS = ('macos', 'iphone')


def platform_policy(root):
    policy = json.loads((root / 'factory/ownership.json').read_text())['ci']['platform_paths']
    if (set(policy) != set(PLATFORMS) or any(not isinstance(patterns, list) or not patterns
            or any(not isinstance(pattern, str) or not pattern for pattern in patterns)
            for patterns in policy.values())):
        raise ValueError('Invalid platform path policy')
    return policy


def path_platforms(path, policy):
    # Shared targets and unfamiliar paths must exercise both consumers.
    matches_platform = tuple(platform for platform in PLATFORMS
                             if any(fnmatch.fnmatchcase(path, pattern) for pattern in policy[platform]))
    if len(matches_platform) > 1:
        raise ValueError(f'Ambiguous platform ownership for {path}')
    return matches_platform or PLATFORMS
