# Detailed Deployment Guide for AWS EC2 (Ubuntu)

This guide is designed to teach you **how** to deploy your Django project and **why** we take each step. It covers setting up an **AWS EC2 Server**, configuring **Nginx** (Web Server) and **Gunicorn** (App Server), and securing your database.

---

## 1. Launching Your Server (AWS Console)
**Goal:** Rent a computer (Virtual Machine) in the cloud that runs 24/7.

1.  **Login:** Go to [aws.amazon.com/console](https://aws.amazon.com/console).
2.  **Find Service:** Search for **"EC2"** in the top bar and click **"Instances"** (left menu).
3.  **Start:** Click the orange **"Launch Instances"** button.
4.  **Configure:**
    *   **Name:** `Myopia-Server`
    *   **OS (AMI):** Choose **Ubuntu** (Server 24.04 LTS). *Why? It's the standard for web servers.*
    *   **Instance Type:** `t2.micro` (Limit: Free Tier).
5.  **Key Pair (The Login Key):**
    *   Click **"Create new key pair"**.
    *   Name: `myopia-key`.
    *   **Action:** It will assume `.pem`. Click Create.
    *   **Important:** This downloads a file to your computer. **Move it** to a safe folder (e.g., `Desktop\Myopia_Analysis`). You cannot download it again.
6.  **Network Settings (Firewall):**
    *   Check ✅ **Allow SSH traffic from** -> Select **"My IP"** (Security best practice).
    *   Check ✅ **Allow HTTP traffic from the internet** (Allows anyone to see your site).
    *   Check ✅ **Allow HTTPS traffic from the internet**.
7.  **Launch:** Click **Launch Instance**.

---

## 2. Connecting to the Server (Windows)
**Goal:** Open a secure command line connection from your PC to the cloud server using the Key Pair.

**Prerequisite:** Open **PowerShell** and navigate to where your `.pem` key is.
```powershell
cd "C:\Users\Manish Navale\Desktop\Myopia_Analysis"
```

**Step A: Secure the Key (Critical)**
*Why:* SSH requires your key file to be "private". If Windows allows other users to read it, SSH will refuse to connect.
Run these 3 commands one by one:
```powershell
# 1. Reset permissions to default
icacls.exe "Myopia_Study.pem" /reset

# 2. Grant read-only access strictly to YOU
icacls.exe "Myopia_Study.pem" /grant:r "$($env:USERNAME):(r)"

# 3. Remove permissions for everyone else
icacls.exe "Myopia_Study.pem" /inheritance:d
```

**Step B: Connect via SSH**
*Where:* Find your **Public IPv4 address** in the AWS EC2 Dashboard (click your instance instance ID).
```powershell
# Replace 1.2.3.4 with your actual Public IP
ssh -i "Myopia_Study.pem" ubuntu@65.1.105.187
```

---

## 3. Server Setup (Inside the Remote Terminal)
**Goal:** Turn this empty Linux box into a Python web server.

```bash
# Update the list of available software
sudo apt update

# Install Python tools, Database (Postgres), and Web Server (Nginx)
sudo apt install python3-pip python3-venv python3-dev libpq-dev postgresql postgresql-contrib nginx git -y
```

---

## 4. Database Configuration
**Goal:** Create a production-ready database.
*Why:* SQLite (default) is a simple file. PostgreSQL is a robust server that handles concurrent users securely.

```bash
# 1. Log in to the Postgres tool
sudo -u postgres psql

# 2. Create the Database "Room"
CREATE DATABASE myopia_db;

# 3. Create a unique User "Key"
CREATE USER myopia_user WITH PASSWORD 'strong_password_123';

# 4. Settings for Django compatibility
ALTER ROLE myopia_user SET client_encoding TO 'utf8';
ALTER ROLE myopia_user SET default_transaction_isolation TO 'read committed';
ALTER ROLE myopia_user SET timezone TO '';

# 5. Grant the User access to the Database
GRANT ALL PRIVILEGES ON DATABASE myopia_db TO myopia_user;

# 6. Exit
\q
```

---

## 5. Installing Your Project
**Goal:** Download your code from GitHub and set up the Python environment.

```bash
# Clone your code
git clone https://github.com/Manish-7725/myopia_study.git
cd myopia_study

# Create an isolated Python environment (venv)
python3 -m venv venv
source venv/bin/activate

# Install libraries
pip install -r requirements.txt
pip install gunicorn  # The production server worker
```

**Configure Secrets (.env)**
*Why:* Never hardcode passwords in code. We use environment variables.
```bash
nano .env
```
Paste this config (Ctrl+V):
```env
DEBUG=False
SECRET_KEY=change_this_to_random_characters
DATABASE_URL=postgres://myopia_user:strong_password_123@localhost/myopia_db
ALLOWED_HOSTS=1.2.3.4
```
*Tip: Replace `1.2.3.4` with your Public IP.*
Save: `Ctrl+O`, `Enter`, `Ctrl+X`.

**Apply Changes**
```bash
python manage.py migrate
python manage.py collectstatic
```

---

## 6. Configure Gunicorn (The Worker)
**Goal:** Keep your application running in the background automatically.
*Why:* If your server restarts, you don't want to manually log in to start the site. Systemd handles this.

```bash
sudo nano /etc/systemd/system/gunicorn.service
```
Paste this:
```ini
[Unit]
Description=gunicorn daemon
After=network.target

[Service]
User=ubuntu
Group=www-data
WorkingDirectory=/home/ubuntu/myopia_study
ExecStart=/home/ubuntu/myopia_study/venv/bin/gunicorn --access-logfile - --workers 3 --bind unix:/home/ubuntu/myopia_study/myopia.sock Myopia_Project.wsgi:application

[Install]
WantedBy=multi-user.target
```
Start it:
```bash
sudo systemctl start gunicorn
sudo systemctl enable gunicorn
```

---

## 7. Configure Nginx (The Traffic Cop)
**Goal:** Handle incoming user traffic (Port 80) and route it to Python.
*Why:* Gunicorn is good at Python but bad at handling raw internet connections. Nginx is fast, secure, and handles static files (CSS/Images).

```bash
sudo nano /etc/nginx/sites-available/myopia
```
Paste this:
```nginx
server {
    listen 80;
    server_name 1.2.3.4;  # Your Public IP

    location = /favicon.ico { access_log off; log_not_found off; }
    
    location /static/ {
        root /home/ubuntu/myopia_study/staticfiles;
    }

    location / {
        include proxy_params;
        proxy_pass http://unix:/home/ubuntu/myopia_study/myopia.sock;
    }
}
```
**Activate:**
```bash
sudo ln -s /etc/nginx/sites-available/myopia /etc/nginx/sites-enabled
sudo rm /etc/nginx/sites-enabled/default
sudo nginx -t
sudo systemctl restart nginx
```

## 8. Final Firewall Check
1. Go back to AWS Console > EC2.
2. Click your Instance > "Security" tab.
3. Ensure "Inbound rules" show ports **80 (HTTP)** and **22 (SSH)** are open.
4. **Visit your IP (`http://1.2.3.4`) in Chrome!**
