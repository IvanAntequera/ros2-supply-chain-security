# AI Usage Declaration

## Tools and Models

- **Primary Assistant:** Google Gemini
- **Editor Assistant:** GitHub Copilot (Zed)

## Purpose

Generative AI was used as a technical sparring partner and documentation reviewer across the case study for the following tasks:

- **Environment adaptation and troubleshooting (Tasks 1–2):** Adapting the reference ROS 2 Jazzy lab setup to **ROS 2 Lyrical** (`ros:lyrical-ros-base`) and resolving a `pip3` package conflict with Debian's pre-installed `python3-yaml` during the container build.
- **Security gate policy and reachability analysis (Tasks 1 & 4):** Discussing how to handle 18 `CRITICAL` CVEs flagged in `linux-libc-dev` during CI execution and structuring the time-bounded residual-risk exception in `.trivyignore`.
- **Documentation structuring and review:** Extracting exact component and vulnerability metrics from the local `evidence/` JSON reports and refining `README.md` into clear, concise English aligned with the assignment deliverables.

All environment setup, Task 1 base-image scanning, Docker image builds (`v1` and `v2`), local execution of `syft`, `grype`, `cosign`, `jq`, and `gh` CLI tools, key management, Git operations, and verification of GitHub Actions runs were carried out directly by the author.

## Relevant Prompts and Responses Used

1. **Adapting the lab to ROS 2 Lyrical and fixing the Docker build:**
   - *Prompt summary:* Requested step-by-step guidance to adapt the lab from ROS 2 Jazzy to ROS 2 Lyrical, and later reported a `pip3 install` failure (`error: uninstall-no-record-file`) when trying to install `PyYAML==5.3.1` over the base image's system package.
   - *Outcome used:* Added `--ignore-installed` to the `pip3 install` command in `Dockerfile` so the application dependency installed cleanly alongside Debian's `python3-yaml`, enabling `v1` and `v2` container builds and SBOM comparisons.

2. **Evaluating CI Security Gate failure on `linux-libc-dev` CVEs:**
   - *Prompt summary:* Shared the failing Trivy CI output showing 18 `CRITICAL` CVEs in `linux-libc-dev 7.0.0-44.44` and questioned whether changing the setup was necessary since the blocked run already demonstrated fail-closed gate enforcement.
   - *Outcome used:* Confirmed that the failed run validly proved gate blocking, while documenting the non-reachable C compilation headers in `.trivyignore` allowed the pipeline to also execute and verify the downstream build provenance attestation and pre-deployment check end-to-end.

3. **Extracting metrics and polishing `README.md`:**
   - *Prompt summary:* Used GitHub Copilot in Zed to pull exact package counts and SHA-256 digests from `evidence/`, then asked Google Gemini to review the draft, remove unused references, and rewrite it in direct technical English.
   - *Outcome used:* Produced a concise `README.md` covering all seven deliverables, the deployment decision matrix, and the three discussion questions without inflated claims.

## Contributions

- **AI-assisted:** Troubleshooting the `Dockerfile` `pip3` conflict, discussing reachability criteria for `.trivyignore`, suggesting the two-stage GitHub Actions workflow structure, assisting with initial metric extraction from JSON reports, and reviewing/editing `README.md` and this `AI_USAGE.md` file.
- **Author-only:** Creation and configuration of the GitHub repository, independent execution of Task 1 base-image analysis (`ros:lyrical-ros-base`), implementation of `robot_node.py`, `requirements.txt`, `Dockerfile`, and `.trivyignore`, local generation of all SBOMs and vulnerability scans, Cosign key generation and signing/tamper tests, execution and monitoring of GitHub Actions workflows, local provenance verification via `gh attestation verify`, and final editing of all repository documentation.

## Human Validation

All AI suggestions and generated outputs were independently tested and verified against actual tool behavior and repository artifacts:

- **Container build and SBOM diffs:** Built both `ros2-lyrical-app:v1` and `ros2-lyrical-app:v2` locally, ran `syft`, `grype`, `jq`, and `diff` manually, and verified in `evidence/diff-source-v1-vs-v2.patch` and `evidence/grype-v2-report.json` that upgrading `PyYAML` to `6.0.2` resolved the critical application finding while leaving Debian's `python3-yaml` intact.
- **Cryptographic signing and provenance:** Generated the Cosign key pair locally, confirmed `.gitignore` excluded `cosign.key` before every commit, ran both valid and tampered verification checks with `cosign verify-blob` and `gh attestation verify`, and inspected `evidence/provenance-verification.json` to confirm the exact commit SHA and workflow path.
- **CI/CD behavior and report accuracy:** Verified both the blocked and passing GitHub Actions runs directly in the repository's Actions tab, and cross-checked every hash, CVE ID, and package count in `README.md` against the saved files in `evidence/`.
