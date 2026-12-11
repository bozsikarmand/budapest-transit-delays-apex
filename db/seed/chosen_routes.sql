-- ============================================================================
-- seed/chosen_routes.sql - A vizsgalt (kivalasztott) vonalak
--
-- Szempontok (lasd METHODOLOGY.md):
--   * mindharom jarmutipus: villamos (0), busz (3), trolibusz (11)
--   * 4-6 kombinalt vonal = sűrű vonal (csucsidoben 2-3 percenkent) ->
--     a kovetesi ido / osszetorlodas vizsgalatanak alapja
--   * kelet-nyugat es eszak-del iranyok is, bel-es kulsokeruleti szakaszok is
--   * a route_id a statikus GTFS betoltese utan toltodik fel automatikusan
-- ============================================================================
-- Ujrafuttathato: a mar meglevo vonalnal csak a megjegyzest frissiti.
merge into kfg_chosen_route c
using (
  select '1'    as route_short_name, 'villamos, Vizivaros - Belvaros, suru forgalom' as note from dual
  union all
  select '2'    as route_short_name, 'villamos, Jozsefvaros - Koebanya, hosszu varosi szakasz' as note from dual
  union all
  select '4-6'  as route_short_name, 'villamos, SURU kozos palya - a kovetesi ido vizsgalati vonala' as note from dual
  union all
  select '4'    as route_short_name, 'villamos (4-6 kozos palya), betetjarat' as note from dual
  union all
  select '6'    as route_short_name, 'villamos (4-6 kozos palya), betetjarat' as note from dual
  union all
  select '47'   as route_short_name, 'villamos, budai oldal, Deak ter - buda' as note from dual
  union all
  select '51'   as route_short_name, 'villamos, Csepel - Pesterzsebet, Duna-tuli szakasz' as note from dual
  union all
  select '7'    as route_short_name, 'busz, Nagykorut, a legforgalmasabb buszvonal' as note from dual
  union all
  select '8E'   as route_short_name, 'busz, Keleti - Kelenfold, E-jelzes (csucsidoben sűrű)' as note from dual
  union all
  select '105'  as route_short_name, 'busz, Belvaros - Apadhid, atos szakaszok' as note from dual
  union all
  select '70'   as route_short_name, 'trolibusz, Kossuth Lajos utca - Zuglo' as note from dual
  union all
  select '72'   as route_short_name, 'trolibusz, Zugloi korut' as note from dual
  union all
  select '79'   as route_short_name, 'trolibusz, Del-Pest osszekoto' as note from dual
) s
   on (c.route_short_name = s.route_short_name)
 when matched then update set c.note = s.note
 when not matched then insert (route_short_name, note) values (s.route_short_name, s.note);
commit;
