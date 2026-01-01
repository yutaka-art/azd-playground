# azd-playground

Azure Developer CLI（`azd`）をキャッチアップするための検証用リポジトリです。
最小構成の C# API をコンテナ化し、`azd` コマンドで **Azure リソース作成（Provision）から、ACR へのコンテナ Push、App Service での参照設定**まで一連の流れを試しています。

> 目的：`azd` の基本動作（環境管理 / IaC / hooks）を、できるだけ小さい構成で理解する

## 構成概要
- **アプリ**: .NET 8 / Minimal API（C#）
- **コンテナ**: Dockerfile によりビルド
- **Azure リソース**
  - Azure Container Registry (ACR)
  - App Service Plan (Linux)
  - App Service (Web App for Containers)
- **デプロイフロー**
  - `azd provision` で Azure リソースを作成
  - `postprovision` hook で Docker build & push（ACR）
  - Web App が ACR のイメージを参照するよう設定

## 前提条件

ローカル環境に以下が必要です。

- Azure Developer CLI（`azd`）
- Azure CLI（`az`）
- Docker Desktop（Linux コンテナ利用）
- .NET 8 SDK
- Azure サブスクリプション（権限: リソース作成 / ACR / App Service）

## クイックスタート

### 1. Azure へログイン

```powershell
az login --tenant <your-tenant-id>
azd auth login --tenant-id <your-tenant-id>
````

### 2. 初期化（初回のみ）

```powershell
azd init
```

### 3. リソース作成 + コンテナ Push

```powershell
azd provision
```

実行後、出力される `WEB_ENDPOINT` にアクセスして動作確認します。

## 主なコマンド

### コンテナの再ビルド・再 Push（hook だけ実行）

`provision` 済みの環境に対して、アプリ変更後に再デプロイしたい場合：

```powershell
azd hooks run postprovision
```

### リソース削除

```powershell
azd down --purge
```

## ディレクトリ構成

```text
.\repository
├─ azure.yaml                  # azd プロジェクト定義（services / hooks）
├─ infra/
│  ├─ main.bicep               # ACR + App Service などの IaC
│  └─ main.parameters.json     # azd の環境変数をパラメータへ反映
├─ scripts/
│  └─ postprovision.ps1        # build/push & WebApp 設定（azd hook）
└─ web/
   ├─ Program.cs               # Minimal API
   └─ Dockerfile               # コンテナ定義
```
