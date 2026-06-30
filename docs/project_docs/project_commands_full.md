# Myopia Project - Complete Command Reference

## 1. Local Development (Windows)
```powershell
# Activate virtual environment
.\venv\Scripts\activate

# Install new libraries
pip install <library_name>
pip freeze > requirements.txt

# Database & Migrations
python manage.py makemigrations
python manage.py migrate
python manage.py createsuperuser

# Run Code (WSGI - Default)
python manage.py runserver

# Run Code (ASGI - Async/Uvicorn)
# Prereq: pip install "uvicorn[standard]"
uvicorn Myopia_Project.asgi:application --reload

# Git Sync
git status
git add .
git commit -m "Update message"
git push origin main
```

## 2. Server Deployment (AWS / Linux)
**Connection Pre-requisites (Windows Only):**
*Fix "Updates/Permissions" errors for key file.*
```powershell
# Reset and secure key permissions
icacls.exe "Myopia_Study.pem" /reset
icacls.exe "Myopia_Study.pem" /grant:r "$($env:USERNAME):(r)"
icacls.exe "Myopia_Study.pem" /inheritance:d
```

**Connection:**
```bash
ssh -i "Myopia_Study.pem" ubuntu@65.1.105.187
```

**Routine Update (Deploying changes):**
```bash
cd ~/myopia_study

# If git pull fails due to local changes:
git stash
git pull origin main
git stash pop

# Update dependencies if requirements.txt changed
# Note: If 'venv' not found, run: python3 -m venv venv
source venv/bin/activate
pip install -r requirements.txt

# Apply database changes
python3 manage.py migrate

# Collect static files (CSS/JS)
python3 manage.py collectstatic --noinput

# Soft Restart (Apply code changes)
sudo systemctl restart gunicorn

# --- ASGI MIGRATION (Optional) ---
# 1. Install Uvicorn on Server
# source venv/bin/activate
# pip install "uvicorn[standard]"

# 2. Edit Gunicorn Service for ASGI
# sudo nano /etc/systemd/system/gunicorn.service
# Change ExecStart to:
# ExecStart=/home/ubuntu/myopia_study/venv/bin/gunicorn --access-logfile - --workers 3 -k uvicorn.workers.UvicornWorker --bind unix:/run/gunicorn.sock Myopia_Project.asgi:application
#
# 3. Reload Systemd
# sudo systemctl daemon-reload
# sudo systemctl restart gunicorn
```

## 3. Server Maintenance & Troubleshooting
**Service Control (Start/Stop/Restart):**
```bash
# Check status (See if running)
sudo systemctl status gunicorn
sudo systemctl status nginx

# Gunicorn (The Python Application)
sudo systemctl start gunicorn   # Start
sudo systemctl stop gunicorn    # Stop
sudo systemctl restart gunicorn # Restart (Load new code)

# Nginx (The Web Server)
sudo systemctl start nginx      # Start
sudo systemctl stop nginx       # Stop
sudo systemctl restart nginx    # Restart (Load new config)

# Check for config syntax errors
sudo nginx -t
```

**Logs (Crucial for debugging):**
```bash
# Gunicorn (App) Logs
journalctl -u gunicorn -n 50          # Last 50 lines
journalctl -u gunicorn -f             # Follow logs live
journalctl -u gunicorn --since "1 hour ago"

# Nginx (Server) Logs
sudo tail -n 50 /var/log/nginx/error.log
sudo tail -n 50 /var/log/nginx/access.log
```

**Process & Network:**
```bash
# See all python/gunicorn processes
ps aux | grep gunicorn
ps aux | grep "manage.py"

# Kill stuck processes (Dangerous)
sudo pkill gunicorn

# Check what ports are listening
sudo netstat -tulnp
```

**Permissions:**
```bash
# Fix ownership (if getting 403 Forbidden on static files)
sudo chown -R ubuntu:www-data /home/ubuntu/myopia_study/staticfiles
sudo chmod -R 755 /home/ubuntu/myopia_study/staticfiles

# Make sure home directory is accessible to web server
chmod 710 /home/ubuntu
```

**File Verification (Check Uploads):**
```bash
# List all files in project (including hidden .env)
ls -la ~/myopia_study

# List static files (to verify collectstatic)
ls -la ~/myopia_study/staticfiles

# Verify a specific file's content
cat ~/myopia_study/requirements.txt
```

**Common Errors & Fixes:**
```bash
# Error: "venv/bin/activate: No such file or directory"
# Fix: You need to create the virtual environment first.
sudo apt install python3-venv  # Install tool if missing
python3 -m venv venv           # Create the environment
source venv/bin/activate       # Try activating again
pip install -r requirements.txt # Don't forget dependencies!

# Error: "Command 'python' not found"
# Fix: Use 'python3' on Ubuntu, or install 'python-is-python3'
sudo apt install python-is-python3
```

## 4. Configuration Editing (On Server)
**Edit Environment Variables (Interactive):**
```bash
nano .env
# Ctrl+O to save, Enter to confirm, Ctrl+X to exit
```

**Edit Environment Variables (One-Liner Update):**
```bash
ssh -i "Myopia_Study.pem" ubuntu@65.1.105.187 "printf 'DEBUG=False\nSECRET_KEY=django-insecure-prod-key-7725-myopia\nDATABASE_URL=postgres://myopia_user:strong_password_123@localhost/myopia_db\nALLOWED_HOSTS=65.1.105.187,localhost,127.0.0.1\nCORS_ALLOWED_ORIGINS=http://65.1.105.187\nCSRF_TRUSTED_ORIGINS=http://65.1.105.187' > ~/myopia_study/.env && sudo systemctl restart gunicorn nginx"
```

**Edit Nginx Config:**
```bash
sudo nano /etc/nginx/sites-available/myopia
# After editing:
sudo nginx -t
sudo systemctl restart nginx
```

**Edit Gunicorn Service:**
```bash
sudo nano /etc/systemd/system/gunicorn.service
# After editing:
sudo systemctl daemon-reload
sudo systemctl restart gunicorn
```

**Quick Fixes (Advanced):**
```bash
# Search for text in files
grep -r "some_text" .

# Replace text in file directly (Use with caution)
sed -i 's/old_text/new_text/g' filename.py
```

## 5. First Time Setup (Step-by-Step)
**1. System Packages:**
```bash
sudo apt update
sudo apt install python3-pip python3-venv python3-dev libpq-dev postgresql postgresql-contrib nginx git -y
```

**2. Database Configuration:**
```bash
sudo -u postgres psql
# Inside SQL Shell:
# CREATE DATABASE myopia_db;
# CREATE USER myopia_user WITH PASSWORD 'strong_password_123';
# ALTER ROLE myopia_user SET client_encoding TO 'utf8';
# ALTER ROLE myopia_user SET default_transaction_isolation TO 'read committed';
# ALTER ROLE myopia_user SET timezone TO 'UTC';
# GRANT ALL PRIVILEGES ON DATABASE myopia_db TO myopia_user;
# \q
```

**3. Project Setup:**
```bash
git clone https://github.com/Manish-7725/myopia_study.git
cd myopia_study

python3 -m venv venv
source venv/bin/activate
pip install -r requirements.txt
pip install gunicorn
```

**4. Secrets (.env):**
```bash
nano .env
# Content:
# DEBUG=False
# SECRET_KEY=your_random_key
# DATABASE_URL=postgres://myopia_user:strong_password_123@localhost/myopia_db
# ALLOWED_HOSTS=your_public_ip
```

**5. Gunicorn Setup (Service File):**
```bash
sudo nano /etc/systemd/system/gunicorn.service
# Content:
# [Unit]
# Description=gunicorn daemon
# After=network.target
#
# [Service]
# User=ubuntu
# Group=www-data
# WorkingDirectory=/home/ubuntu/myopia_study
# ExecStart=/home/ubuntu/myopia_study/venv/bin/gunicorn --access-logfile - --workers 3 --bind unix:/home/ubuntu/myopia_study/myopia.sock Myopia_Project.wsgi:application
#
# [Install]
# WantedBy=multi-user.target

# Start and Enable:
sudo systemctl start gunicorn
sudo systemctl enable gunicorn
```

**6. Nginx Setup (Web Server):**
```bash
sudo nano /etc/nginx/sites-available/myopia
# Content:
# server {
#     listen 80;
#     server_name your_public_ip;
#
#     location = /favicon.ico { access_log off; log_not_found off; }
#     location /static/ {
#         root /home/ubuntu/myopia_study/staticfiles;
#     }
#     location / {
#         include proxy_params;
#         proxy_pass http://unix:/home/ubuntu/myopia_study/myopia.sock;
#     }
# }

# Link and Restart:
sudo ln -s /etc/nginx/sites-available/myopia /etc/nginx/sites-enabled
sudo rm /etc/nginx/sites-enabled/default
sudo nginx -t
sudo systemctl restart nginx
```

## 6. Data & Utilities
**Data Population:**
```bash
# Server (Linux) - Ensure venv is active
source venv/bin/activate
python3 populate_data.py

# Local (Windows)
python populate_data.py
```

**Deployment Scripts:**
```bash
# Run build script (installs reqs, migrates, collects static)
# Linux Only
chmod +x build.sh
./build.sh
```

## 7. Testing & Debugging
**Tests:**
```bash
# Server (Linux)
source venv/bin/activate
python3 manage.py test

# Local (Windows)
python manage.py test

# Run specific app tests
python3 manage.py test Myopia_Study  # Linux
python manage.py test Myopia_Study   # Windows
```

**Interactive Shell:**
```bash
# Open Django shell
source venv/bin/activate  # If on Linux
python3 manage.py shell   # Linux
python manage.py shell    # Windows
```

## 8. Advanced Server Operations
**Database Management:**
```bash
# Enter Database Shell (SQL)
python3 manage.py dbshell

# Backup Database (to file)
pg_dump -U myopia_user -h localhost myopia_db > backup_$(date +%F).sql

# Restore Database (Warning: Overwrites data)
psql -U myopia_user -h localhost -d myopia_db < backup_file.sql
```

**Django Administration:**
```bash
# Check for security/deployment issues
python3 manage.py check --deploy

# Create new Admin User
python3 manage.py createsuperuser

# Change User Password
python3 manage.py changepassword <username>

# Clear expired sessions
python3 manage.py clearsessions
```

**System Resources:**
```bash
# Check Disk Space
df -h

# Check Memory Usage
free -h

# Monitor System Load (Exit with 'q')
top
```

**File Transfer (Run these from Windows PowerShell, NOT Server):**
```powershell
# Upload file to server
scp -i "Myopia_Study.pem" .\local_file.txt ubuntu@65.1.105.187:~/myopia_study/

# Download file from server
scp -i "Myopia_Study.pem" ubuntu@65.1.105.187:~/myopia_study/remote_file.txt .\
```
