create or replace package body kfg_parse as

  type t_route_by_trip  is table of varchar2(64) index by varchar2(400);   -- az RT trip_id-k hosszuak lehetnek!
  type t_chosen_set     is table of integer index by varchar2(64);
  type t_seen_vehicles  is table of integer index by varchar2(400);        -- a jarmu-azonositok is

  -- --------------------------------------------------------------------------
  -- Belső: kiválasztott route_id-k és trip->route térkép betöltése
  -- --------------------------------------------------------------------------
  procedure load_lookup(
    p_trip_ids      in  kfg_varchar_list,
    p_chosen        out t_chosen_set,
    p_trip_routes   out t_route_by_trip,
    p_static_loaded out boolean
  ) is
    l_n integer;
  begin
    p_chosen := t_chosen_set();
    for r in (select route_id from kfg_chosen_route where route_id is not null) loop
      p_chosen(r.route_id) := 1;
    end loop;

    p_trip_routes := t_route_by_trip();
    select count(*) into l_n from kfg_st_trip;
    p_static_loaded := l_n > 0;

    if p_static_loaded and p_trip_ids is not null and p_trip_ids.count > 0 then
      for r in (
        select trip_id, route_id from kfg_st_trip
        where trip_id in (select column_value from table(p_trip_ids))
      ) loop
        p_trip_routes(r.trip_id) := r.route_id;
      end loop;
    end if;
  end load_lookup;

  -- Szuresi dontes: a statikus menetrend ismereteben csak kivalasztott
  -- vonalak entitasai kerulnek be. Nem-azonosithato trip (pl. ADDED) mindig
  -- bekerul - a modszertan szerint ezek kulon kezelendoek.
  function keep_entity(
    p_trip_id     in varchar2,
    p_chosen      in t_chosen_set,
    p_trip_routes in t_route_by_trip,
    p_loaded      in boolean
  ) return boolean is
    l_route varchar2(64);
  begin
    if not p_loaded or p_trip_id is null then
      return true;
    end if;
    if not p_trip_routes.exists(p_trip_id) then
      return true;  -- nem szerepel a static GTFS-ben (pl. betetjarat) - megtartjuk
    end if;
    l_route := p_trip_routes(p_trip_id);
    return p_chosen.exists(l_route);
  end keep_entity;

  function route_of(
    p_trip_id     in varchar2,
    p_trip_routes in t_route_by_trip
  ) return varchar2 is
  begin
    if p_trip_id is not null and p_trip_routes.exists(p_trip_id) then
      return p_trip_routes(p_trip_id);
    end if;
    return null;
  end route_of;

  -- --------------------------------------------------------------------------
  -- Egy nyers sor feldolgozasa
  -- --------------------------------------------------------------------------
  procedure parse_one(p_raw_id in integer) is
    l_raw          kfg_rt_raw%rowtype;
    l_version      varchar2(20);
    l_hdr_ts       number;
    l_incr         number;
    l_entities     kfg_feed_entity_list;
    l_trip_ids     kfg_varchar_list := kfg_varchar_list();
    l_chosen       t_chosen_set;
    l_trip_routes  t_route_by_trip;
    l_loaded       boolean;
    l_seen         t_seen_vehicles := t_seen_vehicles();
    l_skipped      integer := 0;
    l_errors       integer := 0;
    l_ent_count    integer;
    l_now_epoch    integer;
    l_event_epoch  integer;
    l_errm         varchar2(4000);
    l_note         varchar2(4000);
    l_route        varchar2(64);
    l_trip_id      varchar2(64);
  begin
    select * into l_raw from kfg_rt_raw where raw_id = p_raw_id for update;
    if l_raw.parse_status != 'NEW' then
      commit;  -- lock feloldasa
      return;
    end if;

    -- Statikus zip: atruhazzuk a static loaderre
    if l_raw.feed_type = kfg_fetch.c_feed_gtfs_zip then
      commit;
      kfg_gtfs_static.load_from_raw(p_raw_id);
      return;
    end if;

    -- 1) Dekodolas
    kfg_gtfs_rt.decode_feed(l_raw.payload, l_version, l_hdr_ts, l_incr, l_entities);

    -- STU-szures: a feed a jaratok TELES hatralevo utvonalat kuldi percenkent
    -- (~140e sor/min) - ebol csak a kozeljovoben (30 percen belul) erintett
    -- megallok kellenek az indulasi keses-elemzeshez. A feed sajat idejehez
    -- (l_hdr_ts, epoch mp) merunk.
    l_now_epoch := l_hdr_ts;

    -- 2) Trip osszegyujtes + lookup tablak
    for i in 1 .. l_entities.count loop
      declare
        e kfg_feed_entity := l_entities(i);
      begin
        if e.has_trip_update = 1 and e.trip_update.trip.trip_id is not null then
          l_trip_ids.extend; l_trip_ids(l_trip_ids.count) := e.trip_update.trip.trip_id;
        end if;
        if e.has_vehicle = 1 and e.vehicle.trip.trip_id is not null then
          l_trip_ids.extend; l_trip_ids(l_trip_ids.count) := e.vehicle.trip.trip_id;
        end if;
      end;
    end loop;
    load_lookup(l_trip_ids, l_chosen, l_trip_routes, l_loaded);

    -- 3) Entitasok mentese (entitasonkenti vedelemmel: egy serult entitas
    --    nem viheti el a tobbit)
    for i in 1 .. l_entities.count loop
      declare
        e kfg_feed_entity := l_entities(i);
      begin
        if e.has_trip_update = 1 then
          l_trip_id := e.trip_update.trip.trip_id;
          if l_trip_id is null or not keep_entity(l_trip_id, l_chosen, l_trip_routes, l_loaded) then
            l_skipped := l_skipped + 1;
          else
            l_route := nvl(e.trip_update.trip.route_id, route_of(l_trip_id, l_trip_routes));
            insert into kfg_rt_trip_update (
              raw_id, entity_id, trip_id, route_id, direction_id,
              trip_start_date, trip_start_time, trip_schedule_rel,
              vehicle_id, vehicle_label, tu_timestamp, tu_delay, observed_at
            ) values (
              p_raw_id, e.entity_id, l_trip_id, l_route, e.trip_update.trip.direction_id,
              e.trip_update.trip.start_date, e.trip_update.trip.start_time,
              e.trip_update.trip.schedule_relationship,
              e.trip_update.vehicle.vehicle_id, e.trip_update.vehicle.label,
              e.trip_update.tu_timestamp, e.trip_update.delay, l_raw.fetched_at
            );
            for j in 1 .. e.trip_update.stop_time_updates.count loop
              -- csak a kozeljovoben (30 percen belul) erintett megallok
              l_event_epoch := coalesce(
                e.trip_update.stop_time_updates(j).departure.event_time,
                e.trip_update.stop_time_updates(j).arrival.event_time);
              if l_event_epoch is not null
                 and (l_event_epoch < l_now_epoch - 300
                      or l_event_epoch > l_now_epoch + 1800) then
                l_skipped := l_skipped + 1;
                continue;
              end if;
              insert into kfg_rt_stop_time_update (
                raw_id, trip_id, stop_sequence, stop_id,
                arrival_delay, arrival_time, arrival_uncertainty,
                departure_delay, departure_time, departure_uncertainty,
                schedule_relationship, sched_arrival_time, sched_departure_time,
                observed_at
              ) values (
                p_raw_id, l_trip_id,
                e.trip_update.stop_time_updates(j).stop_sequence,
                e.trip_update.stop_time_updates(j).stop_id,
                e.trip_update.stop_time_updates(j).arrival.delay,
                e.trip_update.stop_time_updates(j).arrival.event_time,
                e.trip_update.stop_time_updates(j).arrival.uncertainty,
                e.trip_update.stop_time_updates(j).departure.delay,
                e.trip_update.stop_time_updates(j).departure.event_time,
                e.trip_update.stop_time_updates(j).departure.uncertainty,
                e.trip_update.stop_time_updates(j).schedule_relationship,
                e.trip_update.stop_time_updates(j).sched_arrival_time,
                e.trip_update.stop_time_updates(j).sched_departure_time,
                l_raw.fetched_at
              );
            end loop;
          end if;
        end if;

        if e.has_vehicle = 1 then
          declare
            l_vid varchar2(400) := trim(nvl(e.vehicle.vehicle.vehicle_id, e.vehicle.vehicle.label));
          begin
            if l_vid is null or l_seen.exists(l_vid) then
              l_skipped := l_skipped + 1;  -- feeden beluli duplikalt jarmu
            else
              l_seen(l_vid) := 1;
              l_trip_id := e.vehicle.trip.trip_id;
              if l_trip_id is not null
                 and not keep_entity(l_trip_id, l_chosen, l_trip_routes, l_loaded) then
                l_skipped := l_skipped + 1;
              else
                l_route := nvl(e.vehicle.trip.route_id, route_of(l_trip_id, l_trip_routes));
                insert into kfg_rt_vehicle_position (
                  raw_id, entity_id, trip_id, route_id, direction_id,
                  trip_start_date, trip_schedule_rel,
                  vehicle_id, vehicle_label, latitude, longitude, bearing, speed,
                  current_stop_sequence, stop_id, current_status, vp_timestamp,
                  congestion_level, occupancy_status, observed_at
                ) values (
                  p_raw_id, e.entity_id, l_trip_id, l_route,
                  e.vehicle.trip.direction_id, e.vehicle.trip.start_date,
                  e.vehicle.trip.schedule_relationship,
                  l_vid, e.vehicle.vehicle.label,
                  e.vehicle.position.latitude, e.vehicle.position.longitude,
                  e.vehicle.position.bearing, e.vehicle.position.speed,
                  e.vehicle.current_stop_sequence, e.vehicle.stop_id,
                  e.vehicle.current_status, e.vehicle.vp_timestamp,
                  e.vehicle.congestion_level, e.vehicle.occupancy_status,
                  l_raw.fetched_at
                );
              end if;
            end if;
          end;
        end if;

        if e.has_alert = 1 then
          declare
            l_alert_row integer;
            l_affects   integer;
          begin
            insert into kfg_rt_alert (
              raw_id, alert_id, cause, effect, header_text, description_text, observed_at
            ) values (
              p_raw_id, e.entity_id, e.alert.cause, e.alert.effect,
              e.alert.header_text, e.alert.description_text, l_raw.fetched_at
            ) returning alert_row_id into l_alert_row;

            for j in 1 .. e.alert.informed_entities.count loop
              declare
                ie kfg_entity_selector := e.alert.informed_entities(j);
              begin
                l_affects := 0;
                if ie.route_id is not null and l_chosen.exists(ie.route_id) then
                  l_affects := 1;
                end if;
                insert into kfg_rt_alert_entity (
                  raw_id, alert_row_id, agency_id, route_id, route_type,
                  trip_id, stop_id, affects_chosen
                ) values (
                  p_raw_id, l_alert_row, ie.agency_id, ie.route_id, ie.route_type,
                  ie.trip.trip_id, ie.stop_id, l_affects
                );
              exception when others then
                null;  -- serult informed entity kihagyhato
              end;
            end loop;
          end;
        end if;
      exception
        when others then
          -- tarhely-megelesi hiba nem entitas-hiba: a tejes batch ertelmetlen
          -- igy tovabb dolgozni (minden beszuras elbukik), a raw ERROR-ra
          -- kerul es ujraprobalhato - a "serult entitas" jelzes pedig
          -- tartosan elvesztene az egesz perc jarmuadatait
          if sqlcode in (-1652, -1653, -1654, -1655, -1691) then
            raise;
          end if;
          l_errors := l_errors + 1;  -- entitas szintu vedelem
          if l_note is null then
            l_note := 'elso serult entitas: ' || e.entity_id || ' - ' || sqlerrm;
          end if;
      end;
    end loop;

    if l_errors > 0 then
      l_note := l_errors || ' entitas serult (kihagyva). ' || l_note;
    end if;
    l_ent_count := l_entities.count;

    update kfg_rt_raw
    set parse_status = 'OK', parsed_at = systimestamp,
        entities_count = l_ent_count, skipped_count = l_skipped,
        error_msg = l_note
    where raw_id = p_raw_id;
    commit;
  exception
    when others then
      rollback;
      l_errm := sqlerrm;
      begin
        update kfg_rt_raw
        set parse_status = 'ERROR', parsed_at = systimestamp,
            error_msg = substr('Parse hiba: ' || l_errm, 1, 4000)
        where raw_id = p_raw_id and parse_status = 'NEW';
        commit;
      exception when others then rollback;
      end;
  end parse_one;

  -- --------------------------------------------------------------------------
  -- Feldolgozasra varok feldolgozasa
  -- --------------------------------------------------------------------------
  procedure parse_pending(p_limit in integer default 100) is
  begin
    -- A GTFS_ZIP kizarva: a ~10 perces statikus betoltes a perces parse jobban
    -- tul sokaig tartana a zarolast (a napi KFG_FETCH_STATIC job tolti be,
    -- lasd kfg_fetch.run_static_fetch).
    for r in (
      select raw_id from kfg_rt_raw
      where parse_status = 'NEW'
        and feed_type <> 'GTFS_ZIP'
      order by raw_id
      fetch first p_limit rows only
    ) loop
      parse_one(r.raw_id);
    end loop;
  end parse_pending;

  -- --------------------------------------------------------------------------
  -- Hibas sor ujraprobalsa
  -- --------------------------------------------------------------------------
  procedure reparse(p_raw_id in integer) is
  begin
    update kfg_rt_raw
    set parse_status = 'NEW', parsed_at = null, error_msg = null
    where raw_id = p_raw_id and parse_status = 'ERROR';
    commit;
    parse_one(p_raw_id);
  end reparse;

end kfg_parse;
/
