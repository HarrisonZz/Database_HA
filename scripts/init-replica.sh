#!/bin/bash

# 停止腳本，如果任何命令失敗
set -e

# ----------------------------------------------------------------
# 1. 變數定義 (這些需要和 docker-compose.yml 內的 primary 匹配)
# ----------------------------------------------------------------
PRIMARY_HOST="primary"
PRIMARY_PORT="5432"
PG_USER="admin"
# PG_PASSWORD 在這裡是 "admin_password"，但因為我們用了 'trust'，所以 pg_basebackup 不會用到它
PG_DATA_DIR="/var/lib/postgresql/data"


# ----------------------------------------------------------------
# 2. 確保資料目錄是空的
# ----------------------------------------------------------------
# pg_basebackup 要求目標資料夾必須是空的
# 我們檢查 'PG_DATA_DIR' 是否為空，如果不為空，就清空它
if [ "$(ls -A $PG_DATA_DIR)" ]; then
    echo "Warning: Data directory $PG_DATA_DIR is not empty. Clearing it..."
    rm -rf $PG_DATA_DIR/*
fi
echo "Data directory cleared."


# ----------------------------------------------------------------
# 3. 等待 Primary 節點準備就緒
# ----------------------------------------------------------------
echo "Waiting for primary node ($PRIMARY_HOST) to be ready..."
# 我們使用 pg_isready 工具來檢查 primary 服務是否真的啟動了
# -h 指定主機, -p 指定埠號, -U 指定使用者, -d 指定資料庫
# -q 是 "quiet" 模式，只回傳狀態碼
until pg_isready -h "$PRIMARY_HOST" -p "$PRIMARY_PORT" -U "$PG_USER" -d "app_db" -q; do
  echo "Primary is not yet ready... sleeping"
  sleep 2
done
echo "Primary node is ready!"


# ----------------------------------------------------------------
# 4. 執行基礎備份 (複製資料)
# ----------------------------------------------------------------
echo "Starting base backup from $PRIMARY_HOST..."
# -D $PG_DATA_DIR  : 指定 replica 要把資料放在哪裡
# -h $PRIMARY_HOST : 指定 primary 的主機名稱
# -U $PG_USER      : 指定用哪個使用者連線
# -p $PRIMARY_PORT : 指定 primary 的埠號
# -vP              : v=詳細輸出, P=顯示進度
# -R               : 這是關鍵！
#                    -R 會自動建立 standby.signal
#                    -R 會自動在 postgresql.auto.conf 中設定 primary_conninfo
pg_basebackup -D $PG_DATA_DIR -h $PRIMARY_HOST -U $PG_USER -p $PRIMARY_PORT -vP -R

echo "Base backup completed."
chown -R postgres:postgres $PG_DATA_DIR
chmod 750 $PG_DATA_DIR

# ----------------------------------------------------------------
# 5. 啟動 PostgreSQL 伺服器 (作為 Replica)
# ----------------------------------------------------------------
echo "Starting PostgreSQL in standby mode..."
# 因為 -R 已經建立了 standby.signal，
# 所以當我們執行 'postgres' 預設命令時，
# 它會自動以 "standby" (備援) 模式啟動。
exec gosu postgres postgres