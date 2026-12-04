import os, uuid, re, shutil
from datetime import datetime, timedelta, timezone
from pathlib import Path
from fastapi import FastAPI, Depends, HTTPException, UploadFile, File, Form
from fastapi.middleware.cors import CORSMiddleware
from fastapi.security import OAuth2PasswordBearer
from jose import jwt, JWTError
from passlib.context import CryptContext
from pydantic import BaseModel, EmailStr, Field
from sqlalchemy import create_engine, String, Integer, Text, DateTime, ForeignKey, select
from sqlalchemy.orm import DeclarativeBase, Mapped, mapped_column, sessionmaker, Session

DATABASE_URL=os.getenv('DATABASE_URL','sqlite:///./noor.db')
connect_args={'check_same_thread':False} if DATABASE_URL.startswith('sqlite') else {}
engine=create_engine(DATABASE_URL,connect_args=connect_args,pool_pre_ping=True)
SessionLocal=sessionmaker(bind=engine,autoflush=False)
SECRET_KEY=os.getenv('SECRET_KEY','CHANGE_THIS_SECRET_BEFORE_DEPLOYMENT')
ALGORITHM='HS256'; TOKEN_MINUTES=60*24*7
UPLOAD_DIR=Path(os.getenv('UPLOAD_DIR','uploads')); UPLOAD_DIR.mkdir(parents=True,exist_ok=True)

class Base(DeclarativeBase): pass
class User(Base):
    __tablename__='users'
    id:Mapped[int]=mapped_column(primary_key=True); email:Mapped[str]=mapped_column(String(255),unique=True,index=True); username:Mapped[str]=mapped_column(String(40),unique=True,index=True); password_hash:Mapped[str]=mapped_column(String(255)); role:Mapped[str]=mapped_column(String(20),default='user'); created_at:Mapped[datetime]=mapped_column(DateTime,default=lambda:datetime.now(timezone.utc))
class Post(Base):
    __tablename__='posts'
    id:Mapped[int]=mapped_column(primary_key=True); user_id:Mapped[int]=mapped_column(ForeignKey('users.id')); text:Mapped[str]=mapped_column(Text,default=''); media_path:Mapped[str|None]=mapped_column(String(500),nullable=True); media_type:Mapped[str|None]=mapped_column(String(30),nullable=True); status:Mapped[str]=mapped_column(String(20),default='UNDER_REVIEW'); reason:Mapped[str]=mapped_column(Text,default=''); created_at:Mapped[datetime]=mapped_column(DateTime,default=lambda:datetime.now(timezone.utc)); likes:Mapped[int]=mapped_column(Integer,default=0)
class Review(Base):
    __tablename__='reviews'
    id:Mapped[int]=mapped_column(primary_key=True); post_id:Mapped[int]=mapped_column(ForeignKey('posts.id')); reviewer_id:Mapped[int]=mapped_column(ForeignKey('users.id')); decision:Mapped[str]=mapped_column(String(20)); reason:Mapped[str]=mapped_column(Text); created_at:Mapped[datetime]=mapped_column(DateTime,default=lambda:datetime.now(timezone.utc))
Base.metadata.create_all(engine)
app=FastAPI(title='NOOR API',version='0.1.0',description='NOOR MVP API')
app.add_middleware(CORSMiddleware,allow_origins=os.getenv('CORS_ORIGINS','*').split(','),allow_credentials=True,allow_methods=['*'],allow_headers=['*'])
pwd=CryptContext(schemes=['bcrypt'],deprecated='auto'); oauth=OAuth2PasswordBearer(tokenUrl='/auth/login')

def db():
    s=SessionLocal()
    try: yield s
    finally: s.close()
def token_for(user): return jwt.encode({'sub':str(user.id),'exp':datetime.now(timezone.utc)+timedelta(minutes=TOKEN_MINUTES)},SECRET_KEY,algorithm=ALGORITHM)
def current_user(token:str=Depends(oauth),s:Session=Depends(db)):
    try: uid=int(jwt.decode(token,SECRET_KEY,algorithms=[ALGORITHM])['sub'])
    except (JWTError,ValueError,KeyError): raise HTTPException(401,'جلسة غير صالحة')
    user=s.get(User,uid)
    if not user: raise HTTPException(401,'الحساب غير موجود')
    return user
def admin(user:User=Depends(current_user)):
    if user.role!='admin': raise HTTPException(403,'صلاحية المشرف مطلوبة')
    return user
class Register(BaseModel): email:EmailStr; username:str=Field(min_length=3,max_length=40,pattern=r'^[a-zA-Z0-9_.]+$'); password:str=Field(min_length=8,max_length=72)
class Login(BaseModel): email:EmailStr; password:str
class TextPost(BaseModel): text:str=Field(min_length=1,max_length=5000)

@app.get('/health')
def health(): return {'status':'ok','service':'NOOR API'}
@app.post('/auth/register')
def register(data:Register,s:Session=Depends(db)):
    if s.scalar(select(User).where((User.email==data.email)|(User.username==data.username))): raise HTTPException(409,'البريد أو اسم المستخدم مستخدم بالفعل')
    u=User(email=data.email,username=data.username,password_hash=pwd.hash(data.password)); s.add(u); s.commit(); s.refresh(u)
    return {'access_token':token_for(u),'token_type':'bearer','user':{'id':u.id,'username':u.username}}
@app.post('/auth/login')
def login(data:Login,s:Session=Depends(db)):
    u=s.scalar(select(User).where(User.email==data.email))
    if not u or not pwd.verify(data.password,u.password_hash): raise HTTPException(401,'بيانات الدخول غير صحيحة')
    return {'access_token':token_for(u),'token_type':'bearer','user':{'id':u.id,'username':u.username}}

AUTO_PUBLISH=os.getenv('AUTO_PUBLISH','true').lower()=='true'
def text_screen(text:str):
    # Lightweight first-pass rules only; this is NOT an AI classifier.
    patterns=[r'\b(?:porn|xxx|nude|nudes)\b',r'\b(?:kill yourself|go die)\b']
    if any(re.search(p,text,re.I) for p in patterns): return 'UNDER_REVIEW','قد يتضمن النص محتوى جنسياً أو إساءة؛ يلزم تحقق بشري.'
    if AUTO_PUBLISH: return 'APPROVED','نُشر تلقائياً.'
    return 'UNDER_REVIEW','بانتظار المراجعة قبل النشر. لا يعتمد هذا الإصدار على فحص آلي قطعي.'
@app.post('/posts')
def create_post(data:TextPost,u:User=Depends(current_user),s:Session=Depends(db)):
    status,reason=text_screen(data.text); p=Post(user_id=u.id,text=data.text,status=status,reason=reason); s.add(p); s.commit(); s.refresh(p); return {'id':p.id,'status':p.status,'reason':p.reason}
@app.post('/posts/media')
def create_media(text:str=Form(''),file:UploadFile=File(...),u:User=Depends(current_user),s:Session=Depends(db)):
    allowed={'image/jpeg':'image','image/png':'image','image/webp':'image','video/mp4':'video','video/quicktime':'video','video/webm':'video'}
    if file.content_type not in allowed: raise HTTPException(415,'نوع الملف غير مدعوم')
    ext=Path(file.filename or '').suffix[:10] or ('.mp4' if allowed[file.content_type]=='video' else '.jpg')
    name=f'{uuid.uuid4().hex}{ext}'; dest=UPLOAD_DIR/name
    size=0
    with dest.open('wb') as out:
        while chunk:=file.file.read(1024*1024):
            size+=len(chunk)
            if size>100*1024*1024: dest.unlink(missing_ok=True); raise HTTPException(413,'الحد الأقصى 100 ميغابايت')
            out.write(chunk)
    p=Post(user_id=u.id,text=text,media_path=str(dest),media_type=allowed[file.content_type],status='APPROVED' if AUTO_PUBLISH else 'UNDER_REVIEW',reason='نُشر تلقائياً.' if AUTO_PUBLISH else 'الوسائط محجوبة عن الجمهور حتى المراجعة البشرية.')
    s.add(p); s.commit(); s.refresh(p); return {'id':p.id,'status':p.status,'reason':p.reason}
@app.get('/posts/feed')
def feed(s:Session=Depends(db),u:User=Depends(current_user)):
    rows=s.scalars(select(Post).where(Post.status=='APPROVED').order_by(Post.created_at.desc()).limit(50)).all()
    return {'items':[{'id':p.id,'username':s.get(User,p.user_id).username,'text':p.text,'media_type':p.media_type,'media_url':f'/media/{Path(p.media_path).name}' if p.media_path else None,'likes':p.likes,'created_at':p.created_at.isoformat()} for p in rows]}
@app.get('/media/{name}')
def media(name:str,u:User=Depends(current_user),s:Session=Depends(db)):
    from fastapi.responses import FileResponse
    p=s.scalar(select(Post).where(Post.media_path.like(f'%/{name}'),Post.status=='APPROVED'))
    if not p: raise HTTPException(404,'الملف غير متاح')
    path=UPLOAD_DIR/name
    if not path.exists(): raise HTTPException(404,'الملف غير موجود')
    return FileResponse(path)
@app.get('/admin/review')
def review_queue(u:User=Depends(admin),s:Session=Depends(db)):
    rows=s.scalars(select(Post).where(Post.status=='UNDER_REVIEW').order_by(Post.created_at)).all()
    return {'items':[{'id':p.id,'user_id':p.user_id,'text':p.text,'media_type':p.media_type,'status':p.status,'reason':p.reason} for p in rows]}
@app.post('/admin/posts/{post_id}/decision')
def decision(post_id:int,decision:str,reason:str='',u:User=Depends(admin),s:Session=Depends(db)):
    if decision not in ('APPROVED','REJECTED','BLOCKED'): raise HTTPException(400,'قرار غير صالح')
    p=s.get(Post,post_id)
    if not p: raise HTTPException(404,'المنشور غير موجود')
    p.status=decision; p.reason=reason or 'قرار مراجعة بشرية'; s.add(Review(post_id=p.id,reviewer_id=u.id,decision=decision,reason=p.reason)); s.commit()
    return {'id':p.id,'status':p.status,'reason':p.reason}
@app.get('/admin/reviews')
def review_history(u:User=Depends(admin),s:Session=Depends(db)):
    rows=s.scalars(select(Review).order_by(Review.created_at.desc()).limit(200)).all()
    return {'items':[{'post_id':r.post_id,'reviewer_id':r.reviewer_id,'decision':r.decision,'reason':r.reason,'created_at':r.created_at.isoformat()} for r in rows]}

@app.get('/notifications')
def notifications(u:User=Depends(current_user),s:Session=Depends(db)):
    rows=s.scalars(select(Post).where(Post.user_id==u.id,Post.status.in_(['APPROVED','REJECTED'])).order_by(Post.created_at.desc()).limit(30)).all()
    out=[]
    for p in rows:
        ok=p.status=='APPROVED'
        out.append({'id':f'post-{p.id}-{p.status}','type':'approved' if ok else 'rejected','title':'تم نشر منشورك ✅' if ok else 'تم رفض منشورك','body':(p.text or '')[:80] if ok else (p.reason or 'لم يستوفِ شروط النشر'),'created_at':p.created_at.isoformat()})
    return {'items':out}

@app.on_event('startup')
def ensure_admin():
    e=os.getenv('ADMIN_EMAIL'); pw=os.getenv('ADMIN_PASSWORD')
    if not e or not pw: return
    s=SessionLocal()
    try:
        u=s.scalar(select(User).where(User.email==e))
        if u: u.role='admin'; u.password_hash=pwd.hash(pw)
        else: s.add(User(email=e,username=os.getenv('ADMIN_USERNAME','noor_admin'),password_hash=pwd.hash(pw),role='admin'))
        s.commit()
    finally: s.close()
