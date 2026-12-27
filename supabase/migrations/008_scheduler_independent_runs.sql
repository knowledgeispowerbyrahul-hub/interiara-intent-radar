-- Manual and scheduled runs are independent; one scheduled run per matching segment per Dubai day.
do $migration$
declare def text; old_clause text:='r.owner_id=s.owner_id and r.category_id=q.category_id'; new_clause text:='r.owner_id=s.owner_id and r.scheduled and r.category_id=q.category_id';
begin
 select pg_get_functiondef('public.radar_scheduler_claim(text)'::regprocedure) into def;
 if position(old_clause in def)=0 then raise exception 'Scheduler claim definition changed; review migration';end if;
 execute replace(def,old_clause,new_clause);
end;
$migration$;
