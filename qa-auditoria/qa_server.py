"""Servidor QA local. Nunca acepta una base remota ni usa proveedores reales."""
import asyncio
from datetime import date, datetime, timedelta, timezone, time
import os
from pathlib import Path
import sys
from types import SimpleNamespace
from uuid import UUID, uuid5, NAMESPACE_URL

ROOT=Path(__file__).resolve().parents[2]
os.environ['DATABASE_URL']='postgresql+asyncpg://agecare_test:local-ephemeral-test-only@127.0.0.1:55432/agecare_product_qa'
os.environ['DATABASE_SSL']='false'
os.environ['JWT_SECRET']='local-isolated-tests-only-at-least-32-characters'
os.environ['ENVIRONMENT']='development'
os.environ['AI_ENABLED']='true'
os.environ['NVIDIA_API_KEY']='synthetic-not-live'
os.environ['AI_MODEL']='local-provider-stub'
os.environ['EMAIL_ENABLED']='false'
os.environ['PUSH_ENABLED']='false'
sys.path.insert(0,str(ROOT/'backend'))
import uvicorn
from sqlalchemy import text, select
from pydantic import SecretStr
from app.main import app
from app.core.database import engine, AsyncSessionLocal
from app.core.security import hash_password
from app.models.user import User
from app.models.patient import Patient
from app.models.patient_member import PatientMember
from app.models.enums import RoleType
from app.models.shared_care import PhotoStorageLock,CareControl
from app.models.marketplace import CaregiverListing
from app.models.routine import RoutineActivity
from app.features.routine import SANTIAGO
from app.features import email_confirmation, circle_router, assistant_router

mailbox={}
async def confirmation(user,url):mailbox[user.email]=url;return True
async def invitation(email,patient,role,url):mailbox[email]=url;return 'sent'
async def ai(context,question):return 'Respuesta del proveedor simulado para QA. Solo datos ficticios.'
email_confirmation.send_confirmation_message=confirmation
email_confirmation.get_settings=lambda:SimpleNamespace(email_enabled=True,brevo_api_key=SecretStr('synthetic-not-live'),email_from='qa@example.org',app_public_url='https://qa.agecare.example.org')
circle_router.send_invitation=invitation
assistant_router.generate_answer=ai

@app.get('/__qa/mailbox')
async def messages(email:str):return {'url':mailbox.get(email)}

def ident(name):return uuid5(NAMESPACE_URL,'agecare-qa-20261026/'+name)

async def seed():
    assert engine.url.host=='127.0.0.1' and engine.url.port==55432 and engine.url.database=='agecare_product_qa'
    async with engine.begin() as connection:
        await connection.execute(text('TRUNCATE users, patients, photo_storage_lock RESTART IDENTITY CASCADE'))
    password=hash_password('Synthetic123!')
    async with AsyncSessionLocal() as db:
        users={}
        for name,role,full in [('family_a','family','Familia Uno de prueba'),('family_b','family','Familia Dos de prueba'),('caregiver','caregiver','Cuidadora de prueba'),('doctor','doctor','Profesional de prueba'),('elder','elder','Elena de prueba'),('elder_b','elder','Pedro de prueba'),('caregiver_waiting','caregiver','Cuidadora sin círculo')]:
            user=User(id=ident(name),email=name+'@example.org',full_name=full,profile_role=RoleType(role),email_verified=True,password_hash=password)
            users[name]=user;db.add(user)
        await db.flush()
        for owner,elder in [('family_a','elder'),('family_b','elder_b')]:
            patient=Patient(id=ident(owner+'/patient'),full_name=users[elder].full_name,birth_date=date(1950,1,1),conditions=['Dato ficticio'],notes='Nota ficticia. Un control anterior fue el 19-10-2020.')
            db.add(patient);await db.flush()
            db.add(PatientMember(patient_id=patient.id,user_id=users[owner].id,role=RoleType.FAMILY,is_owner=True))
            db.add(PatientMember(patient_id=patient.id,user_id=users[elder].id,role=RoleType.ELDER,is_owner=False))
            if owner=='family_a':
                for role in ('doctor','caregiver'):db.add(PatientMember(patient_id=patient.id,user_id=users[role].id,role=RoleType(role),is_owner=False))
        db.add(PhotoStorageLock(id=1))
        db.add(CaregiverListing(user_id=users['caregiver'].id,display_name='Cuidadora de prueba',commune='Santiago',introduction='Perfil ficticio para pruebas de integración.',services='Acompañamiento',availability='Mañanas',years_experience=2,published=True,version=1))
        today=datetime.now(timezone.utc).astimezone(SANTIAGO).date()
        for i,clock in enumerate((time(9),time(12,30),time(14))):
            db.add(RoutineActivity(id=ident('activity/'+str(i)),patient_id=ident('family_a/patient'),author_id=users['family_a'].id,client_id=ident('client/'+str(i)),title=['Paseo de prueba','Lectura de prueba','Música de prueba'][i],notes='Solo para QA local',scheduled_at=datetime.combine(today,clock,tzinfo=SANTIAGO)))
        db.add(CareControl(patient_id=ident('family_a/patient'),author_id=users['doctor'].id,control_date=today-timedelta(days=5),notes='Control histórico ficticio'))
        await db.commit()
    await engine.dispose()

if __name__=='__main__':
    asyncio.run(seed())
    uvicorn.run(app,host='127.0.0.1',port=8126,log_level='warning')
