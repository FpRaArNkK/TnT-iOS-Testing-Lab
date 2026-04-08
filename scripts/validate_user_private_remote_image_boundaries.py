#!/usr/bin/env python3

import re
import sys
from pathlib import Path


REPOSITORY_ROOT = Path(__file__).resolve().parents[1]
PROJECTS_ROOT = REPOSITORY_ROOT / "TnT" / "Projects"

WORKOUT_CARD = (
    PROJECTS_ROOT
    / "DesignSystem"
    / "Sources"
    / "Components"
    / "Card"
    / "TWorkoutCard.swift"
)
RECORD_CARD = (
    PROJECTS_ROOT
    / "DesignSystem"
    / "Sources"
    / "Components"
    / "Card"
    / "TRecordCard.swift"
)
TRAINEE_HOME = (
    PROJECTS_ROOT
    / "Presentation"
    / "Sources"
    / "Home"
    / "Trainee"
    / "TraineeHomeView.swift"
)
USER_PRIVATE_PRESENTATION_PATHS = (
    PROJECTS_ROOT
    / "Presentation"
    / "Sources"
    / "Onboarding"
    / "Trainer"
    / "Login"
    / "Connection"
    / "ConnectedTraineeProfileView.swift",
    PROJECTS_ROOT
    / "Presentation"
    / "Sources"
    / "Onboarding"
    / "Trainer"
    / "Login"
    / "Connection"
    / "ConnectionCompleteView.swift",
    PROJECTS_ROOT
    / "Presentation"
    / "Sources"
    / "Onboarding"
    / "Trainee"
    / "TraineeConnectionComplete"
    / "TraineeConnectionCompleteView.swift",
    PROJECTS_ROOT
    / "Presentation"
    / "Sources"
    / "Onboarding"
    / "Trainee"
    / "TraineeProfileCompletion"
    / "ProfileCompletionView.swift",
)


def fail(message: str) -> None:
    print(f"error: {message}", file=sys.stderr)
    raise SystemExit(1)


def read(path: Path) -> str:
    if not path.is_file():
        fail(f"missing expected source: {path.relative_to(REPOSITORY_ROOT)}")
    return path.read_text(encoding="utf-8")


def initializer_signatures(source: str) -> list[str]:
    signatures: list[str] = []
    search_start = 0
    initializer_pattern = re.compile(r"public\s+init(?:<[^>{}]*>)?\s*\(")
    while True:
        match = initializer_pattern.search(source, search_start)
        if match is None:
            return signatures

        start = match.start()
        index = match.end()
        depth = 1
        while index < len(source) and depth > 0:
            if source[index] == "(":
                depth += 1
            elif source[index] == ")":
                depth -= 1
            index += 1
        if depth != 0:
            fail("unterminated public initializer signature")

        signatures.append(source[start:index])
        search_start = index


def validate_card_renderer_boundary(path: Path, card_name: str) -> None:
    source = read(path)
    if "AsyncImage" in source:
        fail(f"{card_name} must not own remote image loading")
    if "AnyView" in source or "imageSectionOverride" in source:
        fail(f"{card_name} must use a typed image renderer")
    if f"public struct {card_name}<ImageSection: View>" not in source:
        fail(f"{card_name} must expose a typed image renderer")

    signatures = initializer_signatures(source)
    remote_signatures = [
        signature for signature in signatures if "imgURL:" in signature
    ]
    if not remote_signatures:
        fail(f"{card_name} is missing its remote-image initializer")
    if any("imageSection:" not in signature for signature in remote_signatures):
        fail(f"{card_name} must require a renderer whenever it accepts imgURL")

    no_image_signatures = [
        signature
        for signature in signatures
        if "imgURL:" not in signature and "imageSection:" not in signature
    ]
    if not no_image_signatures:
        fail(f"{card_name} is missing its explicit no-image initializer")


def validate_card_boundaries() -> None:
    validate_card_renderer_boundary(RECORD_CARD, "TRecordCard")
    validate_card_renderer_boundary(WORKOUT_CARD, "TWorkoutCard")

    trainee_home = read(TRAINEE_HOME)
    if "WorkoutTrainerImage(url: url)" not in trainee_home:
        fail("TraineeHomeView must inject the workout trainer image renderer")
    if "struct WorkoutTrainerImage" not in trainee_home:
        fail("TraineeHomeView is missing its workout trainer image renderer")

    workout_renderer = trainee_home.split("struct WorkoutTrainerImage", maxsplit=1)[1]
    workout_renderer = workout_renderer.split("private struct RecordImage", maxsplit=1)[0]
    if "CachedRemoteImage(url: url)" not in workout_renderer:
        fail("workout trainer profile images must use CachedRemoteImage")
    if "AsyncImage" in workout_renderer:
        fail("workout trainer profile images must not bypass RemoteImagePipeline")


def validate_onboarding_boundaries() -> None:
    for path in USER_PRIVATE_PRESENTATION_PATHS:
        source = read(path)
        relative_path = path.relative_to(REPOSITORY_ROOT)
        if "AsyncImage" in source:
            fail(f"user-private profile image bypass remains in {relative_path}")
        if "CachedRemoteImage" not in source:
            fail(f"CachedRemoteImage is missing from {relative_path}")


def validate_production_async_image_allowlist() -> None:
    design_system_root = PROJECTS_ROOT / "DesignSystem" / "Sources"
    design_system_async_image_paths = {
        path.relative_to(REPOSITORY_ROOT)
        for path in design_system_root.rglob("*.swift")
        if "AsyncImage(" in read(path)
    }
    if design_system_async_image_paths:
        formatted_paths = ", ".join(sorted(map(str, design_system_async_image_paths)))
        fail(f"DesignSystem must not own remote image loading: {formatted_paths}")

    async_image_paths = {
        path.relative_to(REPOSITORY_ROOT)
        for path in PROJECTS_ROOT.rglob("*.swift")
        if "AsyncImage(" in read(path)
    }
    allowed_paths = {
        Path(
            "TnT/Projects/Presentation/Sources/Home/Trainee/TraineeHomeView.swift"
        ),
        Path(
            "TnT/Projects/Presentation/Sources/Home/Trainer/TrainerHomeView.swift"
        ),
    }
    unexpected_paths = async_image_paths - allowed_paths
    if unexpected_paths:
        formatted_paths = ", ".join(sorted(map(str, unexpected_paths)))
        fail(f"unclassified AsyncImage usage: {formatted_paths}")

    performance_exception_paths = (
        TRAINEE_HOME,
        PROJECTS_ROOT
        / "Presentation"
        / "Sources"
        / "Home"
        / "Trainer"
        / "TrainerHomeView.swift",
    )
    for path in performance_exception_paths:
        source = read(path)
        conditional_stack: list[str] = []
        async_image_count = 0
        for line in source.splitlines():
            stripped_line = line.strip()
            if stripped_line.startswith("#if "):
                conditional_stack.append(stripped_line)
            elif stripped_line == "#endif":
                conditional_stack.pop()
            elif "AsyncImage(" in stripped_line:
                async_image_count += 1
                if not any(
                    "TNT_PERFORMANCE_VARIANTS" in condition
                    for condition in conditional_stack
                ):
                    fail(
                        "AsyncImage exception must be compile-gated by "
                        f"TNT_PERFORMANCE_VARIANTS: {path.relative_to(REPOSITORY_ROOT)}"
                    )
        if async_image_count != 1:
            fail(
                "expected exactly one performance AsyncImage exception in "
                f"{path.relative_to(REPOSITORY_ROOT)}"
            )

    trainee_home = read(TRAINEE_HOME)
    for function_name in ("cachedRecordCard", "baselineRecordCard"):
        function_source = trainee_home.split(
            f"private func {function_name}", maxsplit=1
        )[1]
        function_source = function_source.split("private func", maxsplit=1)[0]
        if "TRecordCard(" not in function_source:
            fail(f"{function_name} must render TRecordCard")
        if "imageSection: { url in" not in function_source:
            fail(f"{function_name} must inject the record image renderer")


def main() -> None:
    validate_card_boundaries()
    validate_onboarding_boundaries()
    validate_production_async_image_allowlist()
    print("User-private remote image boundaries: PASSED")


if __name__ == "__main__":
    main()
