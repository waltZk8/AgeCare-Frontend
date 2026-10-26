const shared = ['today','more','account','accessibility','about','notifications'];
const clinical = ['health','calendar','chat','circle','assistant'];
const byRole = {
  family:[...shared,...clinical,'routine','photos','marketplace'],
  caregiver:[...shared,...clinical,'routine','photos','marketplace','caregiver-profile'],
  doctor:[...shared,...clinical,'medications'],
  elder:[...shared,'chat','circle','assistant','routine','photos','entertainment']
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
