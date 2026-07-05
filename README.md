# Multicloud GitOps Platform

> **Terraform으로 AWS·NCP를 단일 계약으로 추상화**해 벤더 종속 없이 이식 가능하게
> 설계하고, **AWS를 primary 운영 환경**으로 **GitHub Actions + ArgoCD(GitOps)** 로
> 배포한 뒤 **Prometheus 풀스택 + SLO** 로 운영하는 DevOps/SRE 플랫폼.

![IaC](https://img.shields.io/badge/IaC-Terraform-7B42BC?logo=terraform&logoColor=white)
![K8s](https://img.shields.io/badge/Orchestration-Kubernetes-326CE5?logo=kubernetes&logoColor=white)
![CI](https://img.shields.io/badge/CI-GitHub_Actions-2088FF?logo=githubactions&logoColor=white)
![GitOps](https://img.shields.io/badge/CD-ArgoCD-EF7B4D?logo=argo&logoColor=white)
![Security](https://img.shields.io/badge/DevSecOps-Trivy_·_Sealed_Secrets-1904DA?logo=trivy&logoColor=white)
![Observability](https://img.shields.io/badge/SRE-Prometheus_·_Grafana_·_Loki-E6522C?logo=prometheus&logoColor=white)
![IaC Clouds](https://img.shields.io/badge/IaC-AWS_·_NCP-success)
![Runtime](https://img.shields.io/badge/Runtime-AWS-FF9900?logo=amazonaws&logoColor=white)

![Architecture](docs/architecture.svg)

## 한 줄 요약
긴 URL을 줄여주는 작은 서비스를 **AWS·NCP 어느 클라우드로도 이식 가능하게** 설계하고
(운영은 AWS primary), 코드 한 줄을 푸시하면 빌드→보안 스캔→배포→관측까지 자동으로
흐르도록 만들었습니다.

## 핵심 역량
| 역량 | 무엇으로 |
|------|----------|
| **IaC / 멀티클라우드** | 단일 Terraform 계약으로 AWS(EKS)·NCP(NKS)를 추상화 — 벤더 락인 회피·이식성 확보 |
| **CI/CD 자동화** | GitHub Actions: 빌드·Trivy 스캔·푸시·매니페스트 갱신 |
| **GitOps** | ArgoCD가 Git을 단일 진실 공급원으로 AWS 클러스터에 자동 동기화 |
| **프로그레시브 딜리버리** | Argo Rollouts Blue-Green(NCP api): Prometheus 자동 분석 게이트 + 수동 승격 + 무중단 롤백 |
| **SRE / 신뢰성** | Prometheus·Grafana·Loki + SLO·에러버짓·알림·장애대응 runbook |
| **DevSecOps** | CI 이미지 취약점 스캔(Trivy) + Sealed Secrets 시크릿 암호화 |

## 기술 스택
| 영역 | 도구 |
|------|------|
| IaC | Terraform |
| 오케스트레이션 | Kubernetes (EKS, NKS), Kustomize |
| CI | GitHub Actions |
| CD / GitOps | ArgoCD |
| 배포 전략 | Argo Rollouts (Blue-Green · 자동 분석 + 수동 승격) |
| 관측성 | Prometheus, Grafana, Loki, Alertmanager |
| 보안 | Trivy, Sealed Secrets |
| 워크로드 | Node.js (URL 단축 서비스), PostgreSQL, Redis |

## 레포 구조
```
.
├── app/             URL 단축 서비스 (api + worker + frontend) + Dockerfile + compose
├── infra/
│   ├── aws/         AWS EKS (Terraform)
│   ├── ncp/         NCP NKS (Terraform)
│   └── modules/     공통 모듈
├── k8s/
│   ├── base/        공통 매니페스트
│   └── overlays/    aws(운영 primary) · ncp(Argo Rollouts Blue-Green)
├── argocd/          ArgoCD Application (aws · ncp)
├── observability/   Prometheus/Grafana/Loki Helm 값 + SLO·알림 + 대시보드
├── .github/workflows/  CI 파이프라인
└── docs/            아키텍처 · 실행 가이드 · runbook
```

## 빠른 시작

> **처음부터 끝까지 따라하려면 → [실행 가이드 (docs/getting-started.md)](docs/getting-started.md)**
> 전체 절차(로컬 → 인프라 → 애드온 → 앱 → 관측성 → 장애 드릴)와 복붙용 명령어 치트시트를 한 문서에 모았습니다.

<details>
<summary><b>1) 로컬에서 앱 먼저 (docker compose)</b></summary>

```bash
cd app && docker compose up --build
# 프론트엔드 http://localhost:8080  ·  메트릭 http://localhost:3000/metrics
curl -X POST localhost:3000/api/shorten -H 'content-type: application/json' \
  -d '{"url":"https://anthropic.com"}'
```
</details>

<details>
<summary><b>2) 인프라 (Terraform)</b></summary>

```bash
cd infra/aws && terraform init && terraform apply   # EKS (운영 primary)
cd ../ncp && terraform init && terraform apply       # NKS — 동일 계약의 이식성 확보용 IaC (운영은 AWS)
```
</details>

<details>
<summary><b>3) GitOps (ArgoCD) · 관측성</b></summary>

- ArgoCD 설치·등록 → `argocd/install-notes.md`
- 시크릿 암호화 → `k8s/SECRETS.md`
- 관측성 스택 설치·장애훈련 → `observability/install-notes.md`
</details>

## SRE — SLO & 운영
- **SLO**: 가용성 99.5% · 리다이렉트 p95 < 300ms ([근거](observability/slo.md))
- **알림**: 에러율·지연·캐시 히트율·404 급증 ([rule](observability/k8s/prometheusrule-slo.yaml))
- **장애대응**: DB/Redis 장애 드릴 + 회고 ([runbook](docs/runbook.md))
- 설계 포인트: **Redis 장애 시 DB 폴백(graceful degradation)** — 캐시 장애가 전체 장애로 번지지 않음
