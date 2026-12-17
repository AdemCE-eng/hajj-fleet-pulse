# Reference data ER diagram

The drawn diagram is [er-diagram.png](er-diagram.png) ([SVG](er-diagram.svg)). The Mermaid source below shows the same model.

```mermaid
erDiagram
    COMPANY ||--o{ OFFICE : includes
    COMPANY o|--o{ BUS : services
    CARRIER o|--o{ BUS : operates
    OFFICE ||--o{ PLAN : owns
    PLAN_TYPE ||--o{ PLAN : classifies
    TRANSPORT_TYPE ||--o{ PLAN : defines
    BUS ||--o| BUS_PLAN_ASSIGNMENT : receives
    PLAN ||--o{ BUS_PLAN_ASSIGNMENT : assigns
    PLAN ||--o{ PLAN_ZONE : uses
    ZONE ||--o{ PLAN_ZONE : serves

    COMPANY {
        bigint company_id PK
        text name UK
    }
    OFFICE {
        bigint office_id PK
        bigint company_id FK
        text office_number
    }
    CARRIER {
        text carrier_code PK
        text name
    }
    BUS {
        bigint b_id PK
        bigint company_id FK
        text carrier_code FK
        text plate
        text category
        integer seats
        boolean synthetic
    }
    PLAN_TYPE {
        bigint plan_type_id PK
        text name UK
    }
    TRANSPORT_TYPE {
        bigint transport_type_id PK
        text name UK
    }
    PLAN {
        uuid plan_id PK
        bigint office_id FK
        bigint plan_type_id FK
        bigint transport_type_id FK
        text period
        integer number_of_buses
        integer allocated_haj
        time timing_start_at
        integer timing_start_at_hijri
        time timing_end_at
        integer timing_end_at_hijri
        geometry path_geom
        geometry internal_path
        timestamp updated_at
    }
    BUS_PLAN_ASSIGNMENT {
        bigint b_id PK, FK
        uuid plan_id FK
    }
    ZONE {
        bigint zone_id PK
        text kind
        text name
        geometry geom
        geometry key_point
        bytea geometry_key
    }
    PLAN_ZONE {
        uuid plan_id PK, FK
        text role PK
        bigint zone_id FK
    }
```

An office number is unique within its company. A plan stores the office ID, and the office supplies its owning company. A physical bus keeps its own service company and carrier. A generated simulator bus can have no physical bus details and still have a plan assignment.

Each plan can use one zone per role. Departure and return parking can point to the same zone. Zone identity uses its kind, name, exact normalized geometry and stop point. Two places with the same name can have separate zone IDs. The course data has one plan with no entrance geometry, so that plan has no entrance link.

The diagram shows the normalized tables in `ref`. The CSV source tables and the API-loaded `ref.bus_plan` feed this model. Route and zone-visit queries can join the GPS bus ID to `ref.bus_plan_assignment`.
