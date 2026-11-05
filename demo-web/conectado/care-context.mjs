// A response belongs to its original account, patient and screen generation.
export function createCareContext(context) {
  let epoch=0;
  const identity=()=>`${context().account?.user_id||''}/${context().record?.patient_id||''}`;
  return {
    capture:()=>({epoch,identity:identity()}),
    valid:ticket=>ticket.epoch===epoch && ticket.identity===identity() && Boolean(context().record),
    reset:()=>{epoch++;}
  };
}
export function santiagoDate(now=new Date()) {
  const parts=new Intl.DateTimeFormat('en-CA',{timeZone:'America/Santiago',year:'numeric',month:'2-digit',day:'2-digit'}).formatToParts(now);
  const value=type=>parts.find(p=>p.type===type).value;
  return `${value('year')}-${value('month')}-${value('day')}`;
}
export function medicationPayload(form) {
  const values=Object.fromEntries(new FormData(form));
  const times=values.times.split(',').map(t=>t.trim()).filter(Boolean);
  if(!times.length || times.length>8 || new Set(times).size!==times.length || times.some(t=>!/^([01]\d|2[0-3]):[0-5]\d$/.test(t)))throw new Error('Indica de 1 a 8 horarios distintos HH:MM, separados por coma.');
  const days_of_week=[...form.querySelectorAll('[name=days]:checked')].map(input=>Number(input.value));
  if(!days_of_week.length)throw new Error('Selecciona al menos un día de la semana.');
  if(values.end_date && values.end_date<values.start_date)throw new Error('La fecha final debe ser igual o posterior al inicio.');
  return {name:values.name.trim(),dose:values.dose.trim(),instructions:values.instructions.trim(),times,days_of_week,start_date:values.start_date,end_date:values.end_date||null};
}
