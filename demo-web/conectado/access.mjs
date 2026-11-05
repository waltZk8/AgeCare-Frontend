const shared = ['today','more','account','accessibility','about','notifications'];
const clinical = ['health','calendar','chat','circle','assistant'];
const byRole = {
  family:[...shared,...clinical,'routine','photos','marketplace','medications','vitals'],
  caregiver:[...shared,...clinical,'routine','photos','marketplace','caregiver-profile','medications','vitals'],
  doctor:[...shared,...clinical,'medications','vitals'],
  elder:[...shared,'chat','circle','assistant','routine','photos','entertainment','medications','vitals']
};
export const effectiveRole = (account,record) => record?.role || account?.profile_role || 'family';
export function allowedViews(account,record,waiting=false) {
  if(waiting)return new Set(['marketplace','caregiver-profile','account','accessibility','about','notifications']);
  if(!record){
    const views=[...shared];
    if(account?.profile_role==='family')views.push('health','circle','marketplace');
    return new Set(views);
  }
  return new Set(byRole[effectiveRole(account,record)] || shared);
}
export function contextLabel(role){
  return role==='elder'?'Mi información':role==='doctor'?'Paciente seleccionado':'Persona que acompaño';
}
