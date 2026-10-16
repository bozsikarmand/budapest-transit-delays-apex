-- ============================================================================
-- seed/chosen_routes.sql - A vizsgalt (kivalasztott) vonalak
--
-- Szempontok (lasd MODSZERTAN.md):
--   * mindharom jarmutipus: villamos (0), busz (3), trolibusz (11)
--   * 4-6 kombinalt vonal = sűrű vonal (csucsidoben 2-3 percenkent) ->
--     a kovetesi ido / osszetorlodas vizsgalatanak alapja
--   * kelet-nyugat es eszak-del iranyok is, bel-es kulsokeruleti szakaszok is
--   * a route_id a statikus GTFS betoltese utan toltodik fel automatikusan
-- ============================================================================
insert into kfg_chosen_route (route_short_name, note) values ('1',   'villamos, Vizivaros - Belvaros, suru forgalom');
insert into kfg_chosen_route (route_short_name, note) values ('2',   'villamos, Jozsefvaros - Koebanya, hosszu varosi szakasz');
insert into kfg_chosen_route (route_short_name, note) values ('4-6', 'villamos, SURU kozos palya - a kovetesi ido vizsgalati vonala');
insert into kfg_chosen_route (route_short_name, note) values ('4',   'villamos (4-6 kozos palya), betetjarat');
insert into kfg_chosen_route (route_short_name, note) values ('6',   'villamos (4-6 kozos palya), betetjarat');
insert into kfg_chosen_route (route_short_name, note) values ('47',  'villamos, budai oldal, Deak ter - buda');
insert into kfg_chosen_route (route_short_name, note) values ('51',  'villamos, Csepel - Pesterzsebet, Duna-tuli szakasz');
insert into kfg_chosen_route (route_short_name, note) values ('7',   'busz, Nagykorut, a legforgalmasabb buszvonal');
insert into kfg_chosen_route (route_short_name, note) values ('8E',  'busz, Keleti - Kelenfold, E-jelzes (csucsidoben sűrű)');
insert into kfg_chosen_route (route_short_name, note) values ('105', 'busz, Belvaros - Apadhid, atos szakaszok');
insert into kfg_chosen_route (route_short_name, note) values ('70',  'trolibusz, Kossuth Lajos utca - Zuglo');
insert into kfg_chosen_route (route_short_name, note) values ('72',  'trolibusz, Zugloi korut');
insert into kfg_chosen_route (route_short_name, note) values ('79',  'trolibusz, Del-Pest osszekoto');
commit;
