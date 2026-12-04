import os
from sqlalchemy import select
from app.main import SessionLocal, User, pwd
email=os.environ['ADMIN_EMAIL']; username=os.getenv('ADMIN_USERNAME','noor_admin'); password=os.environ['ADMIN_PASSWORD']
s=SessionLocal()
try:
    u=s.scalar(select(User).where(User.email==email))
    if u: u.role='admin'; u.password_hash=pwd.hash(password)
    else: s.add(User(email=email,username=username,password_hash=pwd.hash(password),role='admin'))
    s.commit(); print('Admin account created/updated.')
finally: s.close()
