import tomllib
import random
import time
from pathlib import Path


def get_problems() -> dict:
    current_dir = Path(__file__).parent
    with Path(current_dir / "problems.toml").open('rb') as f:
        return tomllib.load(f)

def roll():
    problems = get_problems()["problems"]

    duration = 8.0
    speed_start = 0.02
    speed_end = 0.8

    start = time.monotonic()

    while True:
        elapsed = time.monotonic() - start
        progress = min(elapsed / duration, 1.0)

        # Ease-out cubic
        easing = 1 - (1 - progress) ** 3

        speed = speed_start + (speed_end - speed_start) * easing

        problem_pick = random.choice(problems)

        print("\033[2J\033[H", end="")
        print(f"  🎲 {problem_pick}", flush=True)

        if progress >= 1.0:
            return problem_pick

        time.sleep(speed)

def main():
    problem_pick = roll()
    print(f"\nYour Problem is: {problem_pick}")

if __name__ == "__main__":
    main()