# ROS 2 Lyrical Supply Chain Security

Practical case study implementing software supply chain controls for a containerized ROS 2 Lyrical node (`robot_node.py`): dependency scanning (SCA), CycloneDX SBOM generation, cryptographic signing with Cosign, SLSA build provenance, and fail-closed CI/CD gates.

> **Scope:** This repository is strictly for testing and simulation. Physical deployment on an autonomous robot is out of scope and blocked until functional safety validation, hardware-in-the-loop (HIL) testing, rollback procedures, and runtime monitoring are in place.

## Pipeline Overview

```text
Source -> SCA -> Build -> SBOM -> Security Gate -> Sign/Attest -> Verify -> Simulation Deploy
```

| Path | Role |
|---|---|
| `Dockerfile` | Builds the ROS 2 Lyrical container image with the Python node |
| `requirements.txt` | Direct Python dependency (`PyYAML`) |
| `robot_node.py` | Minimal ROS 2 node loading YAML config via `yaml.safe_load()` |
| `.trivyignore` | Time-bounded exception for non-reachable `linux-libc-dev` CVEs |
| `.gitignore` | Keeps `cosign.key` and temporary tamper-test files out of Git |
| `.github/workflows/provenance.yml` | Two-stage CI/CD workflow (build/gate/attest + verify/deploy) |
| `evidence/` | Saved SBOMs, Trivy/Grype reports, digests, Cosign bundle, and attestation output |

---

## 1. Dependency Analysis & SCA

### Base Image Digest
The container builds on `ros:lyrical-ros-base` (Ubuntu 26.04), which resolved to the following immutable digest (`evidence/image-digests.txt`):

```text
ros@sha256:2c189bf7c3778598c7e3146caaad8a5bef6c68a35994656ba1374248e8bab65f
```

Tags like `:lyrical-ros-base` are mutable and can point to different image layers over time. Pinning by SHA-256 digest guarantees we always reference the exact same bytes, though a digest alone does not prove publisher authenticity or the absence of vulnerabilities.

### Vulnerability Scan Results (Trivy & Grype)

| Target | Scanner | Total | Critical | High | Medium | Low | Other |
|---|---|---:|---:|---:|---:|---:|---:|
| `ros:lyrical-ros-base` | Trivy 0.77.0 | 891 | 13 | 140 | 499 | 239 | — |
| `ros2-lyrical-app:v1` (`PyYAML==5.3.1`) | Grype (DB v6.1.10) | 969 | 5 | 47 | 877 | 26 | 14 |
| `ros2-lyrical-app:v2` (`PyYAML==6.0.2`) | Grype (DB v6.1.10) | 968 | 4 | 47 | 877 | 26 | 14 |

* **Application dependency (`PyYAML`):** In `v1`, Grype flagged `pyyaml 5.3.1` with `GHSA-8q59-q68h-6hv4` (Critical, fixed in `5.4+`). Upgrading `requirements.txt` to `PyYAML==6.0.2` in `v2` eliminated this vulnerability. Note that the base Ubuntu image also includes Debian's `python3-yaml` (`6.0.3-1build1`), so both packages coexist independently inside the container (`pkg:pypi/pyyaml@6.0.2` vs `pkg:deb/ubuntu/python3-yaml@6.0.3-1build1`).
* **Base OS package (`linux-libc-dev`):** Trivy flagged `linux-libc-dev 7.0.0-44.44` with 13 critical CVEs in the local snapshot (and 18 critical CVEs in the CI runner scan).

### Reachability & Remediation Plan

| Component | Action | Justification |
|---|---|---|
| `PyYAML==5.3.1` | **Remediated** (`6.0.2`) | Direct application dependency under our control; upgraded even though `robot_node.py` already uses `yaml.safe_load()`. |
| `linux-libc-dev 7.0.0-44.44` | **Temporary exception** (`.trivyignore`, review `2027-01-15`) | Provides C compilation headers (`/usr/include/linux`), not a running kernel. Docker containers share the host kernel, and our Python node does not compile kernel modules or expose the affected subsystems (Ceph, NFSd, ksmbd, NVMe-oF/RDMA, KVM, Netfilter, Xen). |

---

## 2. SBOM Generation & Inventory Comparison

All SBOMs were generated in CycloneDX `1.7` format using Syft `1.57.2`:

| SBOM File | Components | PURLs | Breakdown (`deb` / `pypi` / `golang`) | SHA-256 |
|---|---:|---:|---|---|
| `sbom-source-v1.json` | 2 | 1 | `0 / 1 / 0` (`pyyaml@5.3.1`) | `d1db36b31b45933cd8b65718653cdc6ddd7c957a221402db92d67488f77cf438` |
| `sbom-source-v2.json` | 2 | 1 | `0 / 1 / 0` (`pyyaml@6.0.2`) | `a6bd5cdfaa746e9c30866e7a9ea569470824dcd102b396048f31d5fd3f02df57` |
| `sbom-image-v1.json` | 39,151 | 813 | `609 / 191 / 13` | `aaf9013375f613553bef4f314908a67f39b94b015584563eb73bda407876883d` |
| `sbom-image-v2.json` | 39,152 | 813 | `609 / 191 / 13` | `0a732cf82853e35765d0766159ac9e571c1d9367cb492d9edb5adaad243dcf1b` |

### Key Observations
* **Source vs. Image coverage gap:** `syft dir:.` only sees the application manifest (`PyYAML`), whereas `syft ros2-lyrical-app` captures the full runtime filesystem—including the Python interpreter, `pip`, ROS 2 Lyrical libraries, and underlying Ubuntu packages.
* **Lockfile limitation:** Because `requirements.txt` has no lockfile with transitive hashes, the source SBOM only captures the top-level declaration rather than a locked dependency graph.
* **Why Trivy and Grype report different counts:** Both tools use different vulnerability databases, update schedules, and package-matching rules (especially when mapping Debian/Ubuntu backported patches against upstream CVE advisories).

---

## 3. Integrity, Signing & Build Provenance

### Local SBOM Signing (Cosign)
We generated an asymmetric key pair (`cosign generate-key-pair`), kept `cosign.key` ignored locally, committed `evidence/cosign.pub`, and signed `evidence/sbom-image-v2.json` with Rekor transparency logging:

```bash
cosign sign-blob --key cosign.key --bundle evidence/sbom-v2.bundle.json evidence/sbom-image-v2.json
cosign verify-blob --key evidence/cosign.pub --bundle evidence/sbom-v2.bundle.json evidence/sbom-image-v2.json
```

* **Valid verification:** Matches SHA-256 `0a732cf82853e35765d0766159ac9e571c1d9367cb492d9edb5adaad243dcf1b` (`evidence/sbom-v2.bundle.json`).
* **Tamper check:** Appending a single line to a copy (`sbom-modified.json`) causes `cosign verify-blob` to reject the file (`exit code 1`).

### CI Build Provenance (GitHub Artifact Attestations)
In `.github/workflows/provenance.yml`, the runner packages `robot-demo.tar.gz` (SHA-256 `4207359064942a260780f05cb3853c266f87e39710f77441c78f37b7ef6aa0f9`) and generates an in-toto / SLSA v1 provenance attestation using OIDC (`actions/attest-build-provenance@v2`).

Verification via GitHub CLI (`evidence/provenance-verification.json`) confirms both the artifact digest and the exact build origin:

```bash
gh attestation verify evidence/provenance-check/robot-demo.tar.gz \
  --repo "IvanAntequera/ros2-supply-chain-security" \
  --signer-workflow "IvanAntequera/ros2-supply-chain-security/.github/workflows/provenance.yml"
```

* **Verified source commit:** `7818b302c8d81615f3e7c8bc3484a23e4673036f`
* **Verified workflow run:** [Run #49145323635](https://github.com/IvanAntequera/ros2-supply-chain-security/actions/runs/49145323635/attempts/1) (all runs visible in [GitHub Actions](https://github.com/IvanAntequera/ros2-supply-chain-security/actions))
* **Tamper check:** Modifying a byte in `robot-demo.tar.gz` changes its SHA-256 and causes `gh attestation verify` to fail (`exit code 1`).

---

## 4. CI/CD Security Gates & Deployment Policy

### Two-Stage Workflow (`.github/workflows/provenance.yml`)
1. **`build-and-gate`:** Scans source dependencies (`trivy fs`), builds the Docker image, generates CycloneDX SBOMs, scans the container image (`trivy image`), enforces two fail-closed gates (`--exit-code 1` on `HIGH,CRITICAL` source issues and fixable `CRITICAL` image issues), signs the provenance attestation, and uploads all JSON reports via `if: always()` so forensic evidence is preserved even when a build fails.
2. **`verify-and-deploy`:** Runs only if `build-and-gate` succeeds (`needs: build-and-gate`). Downloads `robot-demo.tar.gz` and verifies its provenance against our repository and workflow before allowing the simulation deployment step.

### Observed Gate Behavior
* **Fail-closed block:** Before adding `.trivyignore` (commit `2e5b1c9`), the image gate detected the 18 critical `linux-libc-dev` CVEs, aborted `build-and-gate` with `exit code 1`, and skipped `verify-and-deploy`.
* **Controlled pass:** After documenting the non-reachable OS headers in `.trivyignore` (commit `9d72019`), both jobs completed successfully and generated a verified provenance attestation.

### Production Hardening Next Steps
* Pin GitHub Actions (`actions/checkout`, `actions/attest-build-provenance`, etc.) to immutable commit SHAs instead of major tags (`@v2`, `@v4`).
* Pin `FROM ros@sha256:...` in `Dockerfile` and replace `curl | sh` tool installers with checksum-verified binaries.
* Add a Python lockfile (`requirements.lock`) and enable branch protection rules on `main`.

### Deployment Decision Matrix

| Condition | Decision |
|---|---|
| Missing or invalid provenance / wrong signer workflow | **Block** |
| Digest or Cosign signature mismatch | **Block** |
| Unmitigated `HIGH`/`CRITICAL` CVE in application dependencies | **Block or Remediate** |
| Non-reachable OS CVE with documented, time-limited approval | **Time-Limited Exception** |
| Supply chain gates passed, but physical safety validation incomplete | **Block Physical Deployment** |
| All gates passed + provenance verified + simulation scope enforced | **Eligible for Controlled Simulation Release** |

### Final Deployment Recommendation
**Decision: Approved for controlled simulation deployment only.**  
Supply chain integrity and dependency checks pass for `v2`, but deploying onto a physical mobile robot remains blocked until hardware-in-the-loop (HIL) safety tests, emergency stop verification, rollback mechanisms, and runtime monitoring are completed.

---

## 5. Discussion Questions

1. **Does a critical CVE necessarily imply critical operational risk for the robot?**  
   **No.** CVSS severity measures theoretical impact under worst-case conditions, not actual risk in our system. Operational risk depends on reachability, privilege level, network exposure, and physical consequences. Here, the critical CVEs in `linux-libc-dev` affect C headers that are never executed at runtime inside the container, whereas a lower-severity bug in a motor controller or sensor parser could pose a much higher physical safety risk.

2. **Does an SBOM prove that software is secure?**  
   **No.** An SBOM is simply an inventory of what is inside the software. It does not prove that the code is free of vulnerabilities, backdoors, or logic bugs, and its accuracy is limited by what the scanner can detect (for example, missing transitive hashes when no lockfile is used). It only becomes useful for security when paired with continuous vulnerability matching, integrity signing, and provenance.

3. **Does a valid signature guarantee vulnerability-free software?**  
   **No.** A cryptographic signature (like Cosign) only proves integrity and authenticity—that the bytes have not been altered since they were signed by a trusted key. Vulnerable or malicious software can be validly signed just as easily as clean software, which is why signing must be combined with SCA gates and functional testing.

---

## 6. Evidence Index

| File | Description |
|---|---|
| `evidence/image-digests.txt` | Immutable SHA-256 `RepoDigest` for `ros:lyrical-ros-base` |
| `evidence/trivy-base-report.json` | Trivy vulnerability scan of the base image |
| `evidence/grype-v1-report.json` | Grype scan of `v1` image showing `PyYAML 5.3.1` critical CVE |
| `evidence/grype-v2-report.json` | Grype scan of `v2` image confirming `PyYAML` remediation |
| `evidence/sbom-source-v1.json` / `v2.json` | CycloneDX source inventories before and after upgrade |
| `evidence/sbom-image-v1.json` / `v2.json` | CycloneDX full container inventories |
| `evidence/diff-source-v1-vs-v2.patch` | Diff confirming `PyYAML 5.3.1 -> 6.0.2` in source SBOM |
| `evidence/diff-source-vs-image-v1.patch` / `v2.patch` | Diffs highlighting source vs. container inventory gap |
| `evidence/cosign.pub` & `evidence/sbom-v2.bundle.json` | Public verification key and Cosign signature bundle |
| `evidence/sbom-image-v2.sha256` | SHA-256 checksum of the signed v2 image SBOM |
| `evidence/provenance-check/robot-demo.tar.gz` | Packaged artifact generated by GitHub Actions |
| `evidence/provenance-verification.json` | Output of `gh attestation verify` confirming SLSA provenance |
