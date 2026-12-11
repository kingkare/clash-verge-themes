@echo off
chcp 65001 >nul

set "MSG=%~1"
if "%MSG%"=="" (
    set "MSG=Auto sync: %date% %time:~0,8%"
)

echo 1. 正在添加本地修改...
git add .

git diff --cached --quiet
if %errorlevel% neq 0 (
    echo 2. 正在提交到本地仓库: %MSG%
    git commit -m "%MSG%"
) else (
    echo 2. 本地无新改动，跳过 commit
)

echo 3. 正在拉取远程仓库更新...
git pull --rebase
if %errorlevel% neq 0 (
    echo ❌ 拉取失败，可能存在代码冲突，请手动解决后再推送。
    pause
    exit /b 1
)

echo 4. 正在推送到 GitHub...
git push
if %errorlevel% neq 0 (
    echo ❌ 推送失败，请检查网络连接或仓库权限。
    pause
    exit /b 1
)

echo ✅ 同步完成！
pause