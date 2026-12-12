# Architecture

Live view of the full diagram: https://ajit-ai-user.github.io/users-eks-deploy/docs/architecture.html

## As deployed

```mermaid
flowchart TB
  U([Browser]) -->|HTTP :80| LB[AWS Load Balancer<br/>users-ui-svc]

  subgraph AWS["AWS ap-southeast-2"]
    LB
    ECR[(ECR<br/>users-api, users-ui images)]
    CFN[CloudFormation<br/>role: eksctl-cfn-role]

    subgraph VPC["VPC 192.168.0.0/16 (made by eksctl)"]
      IGW[Internet Gateway]
      NAT[NAT Gateway]

      subgraph PUB["Public subnets x3 AZ"]
        N1[Node 1<br/>t3.small]
        N2[Node 2<br/>t3.small]
      end

      subgraph EKS["EKS cluster users-cluster-v3"]
        CP[Control plane<br/>AWS managed]
        UI1[users-ui pod<br/>nginx :80]
        UI2[users-ui pod<br/>nginx :80]
        SVC[users-api-svc<br/>ClusterIP :8080]
        API1[users-api pod<br/>Spring Boot :8080]
        API2[users-api pod<br/>Spring Boot :8080]
      end
    end
  end

  LB --> UI1 & UI2
  UI1 & UI2 -->|/api/*| SVC
  SVC --> API1 & API2
  UI1 -.runs on.- N1
  API1 -.runs on.- N1
  UI2 -.runs on.- N2
  API2 -.runs on.- N2
  CP -->|schedules pods| N1 & N2
  ECR -->|image pull| N1 & N2
  CFN -->|builds| VPC
  IGW --- LB
  NAT --- PUB
```

## Request path

```mermaid
sequenceDiagram
  participant B as Browser
  participant L as Load Balancer
  participant N as nginx (users-ui)
  participant J as Spring Boot (users-api)
  B->>L: GET /
  L->>N: forward
  N-->>B: React app (HTML, JS)
  B->>L: GET /api/users
  L->>N: forward
  N->>J: proxy to users-api-svc:8080
  J-->>N: JSON list of 5 users
  N-->>B: JSON
  Note over B: React draws the users table
```

## Parts and jobs

| Part | Job |
|---|---|
| Load Balancer | Public entry point, port 80 |
| users-ui pods | nginx serves React; proxies `/api/*` to Java |
| users-api-svc | Stable in-cluster address for the Java pods |
| users-api pods | Spring Boot, `GET /api/users` |
| EKS control plane | Schedules pods, AWS runs it |
| Nodes (t3.small x2) | EC2 machines that run the pods |
| ECR | Stores the two Docker images |
| VPC, IGW, NAT | Network eksctl creates for the cluster |
| eksctl-cfn-role | Role CloudFormation uses to build the stacks |

`architecture.html` shows a fuller production design (RDS, ElastiCache, CloudFront, private subnets). That is the target, not what runs today.