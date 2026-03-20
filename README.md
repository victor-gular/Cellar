# Cellar

Wine authentication and vintage verification on the Stacks blockchain. Cellar creates tamper-proof, on-chain records for every bottle of wine from vineyard to glass. Each bottle is registered as a unique asset with a full, immutable provenance history that cannot be altered or forged.

---

## Table of Contents

- [Overview](#overview)
- [Features](#features)
- [Architecture](#architecture)
- [Contract Functions](#contract-functions)
  - [Producer Management](#producer-management)
  - [Certifier Management](#certifier-management)
  - [Bottle Registration](#bottle-registration)
  - [Certification](#certification)
  - [Custody Transfer](#custody-transfer)
  - [Bottle Status Updates](#bottle-status-updates)
  - [Read-Only Queries](#read-only-queries)
- [Error Codes](#error-codes)
- [Constants Reference](#constants-reference)
- [Installation](#installation)
- [Running Tests](#running-tests)
- [Deployment](#deployment)
- [Security Considerations](#security-considerations)

---

## Overview

Cellar solves the counterfeit wine problem by anchoring every bottle's identity and movement history to the Stacks blockchain. A bottle is registered once by an authorised producer and is assigned a permanent on-chain ID. From that point forward, every change of hands, certification, and status update is recorded in an append-only provenance chain. No actor — including the contract owner — can delete or rewrite historical entries.

The system has three classes of participant:

| Role | Description |
|---|---|
| Contract Owner | Deploys the contract, registers producers, and manages certifiers. |
| Producer | A registered winery or negociant that mints bottle records and updates production notes. |
| Certifier | An accredited sommelier, laboratory, or trade body that issues scored certifications. |

Any address may read bottle data and provenance history without permission.

---

## Features

- **Unique bottle identity** — every bottle receives an auto-incremented on-chain ID tied to its vineyard, vintage, batch code, and serial number.
- **Immutable provenance chain** — up to 50 ordered custody entries per bottle record every change of hands, including the handler's principal, custody type, location, and block height.
- **Third-party certification** — accredited certifiers can attach scored, methodological assessments (0–100) to any active bottle. One certification per certifier-bottle pair is enforced.
- **Custody type taxonomy** — six predefined custody types (Vineyard, Negociant, Retailer, Consumer, Auction, Storage) allow provenance chains to be interpreted without ambiguity.
- **Irreversible lifecycle status** — bottles can be marked as Consumed or Lost by the current custodian. Both transitions are permanent and prevent further transfers.
- **Role-gated writes** — producer registration and certifier management are reserved for the contract owner. Bottle registration is restricted to active producers. Custody transfers are restricted to the current custodian.
- **On-chain statistics** — aggregate counters for registered bottles, certifications, and transfers are stored and queryable at any time.
- **No external dependencies** — the contract is self-contained Clarity code with no oracle calls or off-chain reliance.

---

## Architecture

```
Contract Owner
    |
    |-- register-producer  -->  producers map
    |-- add-certifier      -->  certifiers map
    |-- revoke-certifier   -->  certifiers map
    |-- deactivate-producer-->  producers map
    |
Producer (registered)
    |
    |-- register-bottle    -->  bottles map
    |                          provenance map (entry 0, CUSTODY-VINEYARD)
    |-- update-producer-notes --> bottles map
    |
Certifier (active)
    |
    |-- certify-bottle     -->  certifications map
    |
Current Custodian
    |
    |-- transfer-custody   -->  bottles map (current-custodian updated)
    |                          provenance map (new entry appended)
    |-- mark-consumed      -->  bottles map (status = STATUS-CONSUMED)
    |-- mark-lost          -->  bottles map (status = STATUS-LOST)
```

### Data Maps

| Map | Key | Purpose |
|---|---|---|
| `bottles` | `bottle-id` | Core bottle record including identity, production details, and current state. |
| `producers` | `producer` | Registered producer principals and their active status. |
| `certifiers` | `certifier` | Accredited certifier principals and their active status. |
| `certifications` | `(bottle-id, certifier)` | Per-certifier assessment records for a bottle. |
| `provenance` | `(bottle-id, entry-index)` | Ordered custody chain entries. |
| `provenance-count` | `bottle-id` | Tracks the number of provenance entries per bottle. |

---

## Contract Functions

### Producer Management

These functions are restricted to the contract owner.

---

#### `register-producer`

Adds a new winery or negociant to the approved producer list. Only registered producers may mint bottle records.

**Parameters**

| Name | Type | Description |
|---|---|---|
| `producer` | `principal` | The Stacks address of the producer to register. |
| `name` | `(string-ascii 80)` | Human-readable name of the producer or winery. |
| `country` | `(string-ascii 40)` | Country of origin. |

**Returns** `(ok principal)` — the registered producer's address on success.

**Errors** `ERR-NOT-OWNER`, `ERR-INVALID-STRING`

---

#### `deactivate-producer`

Revokes a producer's ability to register new bottles. Existing bottle records are unaffected.

**Parameters**

| Name | Type | Description |
|---|---|---|
| `producer` | `principal` | The address of the producer to deactivate. |

**Returns** `(ok true)`

**Errors** `ERR-NOT-OWNER`, `ERR-NOT-AUTHORIZED`

---

### Certifier Management

These functions are restricted to the contract owner.

---

#### `add-certifier`

Registers an accredited certifier (sommelier, laboratory, trade body) who may issue certifications against bottles.

**Parameters**

| Name | Type | Description |
|---|---|---|
| `certifier` | `principal` | The Stacks address of the certifier. |
| `name` | `(string-ascii 80)` | Human-readable name of the certifier or organisation. |
| `accreditation` | `(string-ascii 80)` | Accreditation body or credential description. |

**Returns** `(ok principal)` — the certifier's address on success.

**Errors** `ERR-NOT-OWNER`, `ERR-CERTIFIER-EXISTS`, `ERR-INVALID-STRING`

---

#### `revoke-certifier`

Deactivates a certifier, preventing them from issuing new certifications. Existing certifications are preserved.

**Parameters**

| Name | Type | Description |
|---|---|---|
| `certifier` | `principal` | The address of the certifier to revoke. |

**Returns** `(ok true)`

**Errors** `ERR-NOT-OWNER`, `ERR-CERTIFIER-NOT-FOUND`

---

### Bottle Registration

Restricted to active registered producers.

---

#### `register-bottle`

Mints a new bottle record on-chain and writes the first provenance entry (custody type: Vineyard). The bottle is assigned the next available `bottle-id` and the caller becomes both the producer and the initial custodian.

**Parameters**

| Name | Type | Description |
|---|---|---|
| `vineyard-name` | `(string-ascii 80)` | Name of the producing vineyard. |
| `region` | `(string-ascii 60)` | Geographic wine region (e.g. Burgundy, Napa Valley). |
| `appellation` | `(string-ascii 60)` | Controlled appellation or designation (e.g. AOC, AVA). |
| `grape-variety` | `(string-ascii 80)` | Primary grape variety or blend description. |
| `vintage-year` | `uint` | Harvest year. Must be between 1800 and 2100 inclusive. |
| `batch-code` | `(string-ascii 40)` | Producer's internal batch or lot identifier. |
| `bottle-size-ml` | `uint` | Bottle volume in millilitres (e.g. 750). Must be greater than 0. |
| `total-in-batch` | `uint` | Total number of bottles in this production batch. Must be greater than 0. |
| `serial-number` | `(string-ascii 40)` | Unique serial number for this individual bottle. |
| `producer-notes` | `(string-ascii 200)` | Optional tasting or production notes supplied by the producer. |
| `initial-location` | `(string-ascii 80)` | Physical location at the time of registration (e.g. cellar address). |

**Returns** `(ok uint)` — the newly assigned `bottle-id`.

**Errors** `ERR-NOT-AUTHORIZED`, `ERR-INVALID-STRING`, `ERR-INVALID-VINTAGE`, `ERR-INVALID-QUANTITY`

---

### Certification

Restricted to active certifiers. Each certifier may certify a given bottle only once.

---

#### `certify-bottle`

Issues a scored certification record against an active bottle. The certification is permanently linked to the certifier's principal and the bottle ID.

**Parameters**

| Name | Type | Description |
|---|---|---|
| `bottle-id` | `uint` | The on-chain ID of the bottle to certify. |
| `score` | `uint` | Numeric quality score between 0 and 100 inclusive. |
| `method` | `(string-ascii 60)` | Assessment methodology used (e.g. "Blind tasting", "Chemical analysis"). |
| `notes` | `(string-ascii 200)` | Detailed certification notes or observations. |
| `passed` | `bool` | Whether the bottle passed the certifier's quality threshold. |

**Returns** `(ok true)`

**Errors** `ERR-NOT-AUTHORIZED`, `ERR-BOTTLE-NOT-FOUND`, `ERR-INVALID-SCORE`, `ERR-INVALID-STRING`, `ERR-ALREADY-CERTIFIED`, `ERR-BOTTLE-CONSUMED`

---

### Custody Transfer

Restricted to the current custodian of the bottle.

---

#### `transfer-custody`

Transfers ownership/custody of an active bottle to a new principal and appends a provenance entry for the incoming custodian. Self-transfers are prohibited.

**Parameters**

| Name | Type | Description |
|---|---|---|
| `bottle-id` | `uint` | The on-chain ID of the bottle to transfer. |
| `new-custodian` | `principal` | The Stacks address of the incoming custodian. Must differ from the caller. |
| `custody-type` | `uint` | One of the six defined custody type constants (1–6). |
| `location` | `(string-ascii 80)` | Physical location to which the bottle is being transferred. |
| `notes` | `(string-ascii 120)` | Optional notes about the transfer (e.g. sale reference, shipping method). |

**Custody Type Values**

| Constant | Value | Meaning |
|---|---|---|
| `CUSTODY-VINEYARD` | `1` | Held by the original producer. |
| `CUSTODY-NEGOCIANT` | `2` | Held by a wine merchant or negociant. |
| `CUSTODY-RETAILER` | `3` | Held by a retail outlet. |
| `CUSTODY-CONSUMER` | `4` | Held by an end consumer. |
| `CUSTODY-AUCTION` | `5` | Held by an auction house. |
| `CUSTODY-STORAGE` | `6` | Held in professional storage (bonded warehouse, etc.). |

**Returns** `(ok true)`

**Errors** `ERR-BOTTLE-NOT-FOUND`, `ERR-NOT-CURRENT-CUSTODIAN`, `ERR-BOTTLE-CONSUMED`, `ERR-TRANSFER-TO-SELF`, `ERR-INVALID-STRING`, `ERR-INVALID-QUANTITY`

---

### Bottle Status Updates

---

#### `mark-consumed`

Permanently marks a bottle as consumed (opened and drunk). The status change is irreversible and no further transfers or certifications may be made. Restricted to the current custodian.

**Parameters**

| Name | Type | Description |
|---|---|---|
| `bottle-id` | `uint` | The on-chain ID of the bottle. |
| `notes` | `(string-ascii 120)` | Notes about the consumption event (e.g. date, occasion). |

**Returns** `(ok true)`

**Errors** `ERR-BOTTLE-NOT-FOUND`, `ERR-NOT-CURRENT-CUSTODIAN`, `ERR-BOTTLE-CONSUMED`

---

#### `mark-lost`

Permanently marks a bottle as lost (theft, breakage, accidental destruction). The status change is irreversible. Restricted to the current custodian.

**Parameters**

| Name | Type | Description |
|---|---|---|
| `bottle-id` | `uint` | The on-chain ID of the bottle. |
| `notes` | `(string-ascii 120)` | Notes describing the loss event. |

**Returns** `(ok true)`

**Errors** `ERR-BOTTLE-NOT-FOUND`, `ERR-NOT-CURRENT-CUSTODIAN`, `ERR-BOTTLE-CONSUMED`

---

#### `update-producer-notes`

Allows the original producer to update the tasting and production notes attached to a bottle at any time, regardless of current custodian or status. Restricted to the producer principal recorded on the bottle.

**Parameters**

| Name | Type | Description |
|---|---|---|
| `bottle-id` | `uint` | The on-chain ID of the bottle. |
| `new-notes` | `(string-ascii 200)` | Replacement producer notes. |

**Returns** `(ok true)`

**Errors** `ERR-BOTTLE-NOT-FOUND`, `ERR-NOT-AUTHORIZED`

---

### Read-Only Queries

All read-only functions are public and require no permissions.

---

#### `get-bottle`

Returns the full bottle record for a given ID, or `none` if the bottle does not exist.

**Parameters:** `bottle-id (uint)`

**Returns** `(optional { vineyard-name, region, appellation, grape-variety, vintage-year, producer, batch-code, bottle-size-ml, total-in-batch, serial-number, status, current-custodian, registered-at-block, producer-notes })`

---

#### `get-producer-info`

Returns the registration record for a producer principal.

**Parameters:** `producer (principal)`

**Returns** `(optional { name, country, registered-at-block, active })`

---

#### `get-certifier-info`

Returns the registration record for a certifier principal.

**Parameters:** `certifier (principal)`

**Returns** `(optional { name, accreditation, added-at-block, active })`

---

#### `get-certification`

Returns the certification record issued by a specific certifier for a specific bottle.

**Parameters:** `bottle-id (uint)`, `certifier (principal)`

**Returns** `(optional { certified-at-block, score, method, notes, passed })`

---

#### `get-provenance-entry`

Returns a single provenance entry by bottle ID and sequential index (zero-based).

**Parameters:** `bottle-id (uint)`, `entry-index (uint)`

**Returns** `(optional { custodian, custody-type, location, transferred-at-block, notes })`

---

#### `get-provenance-length`

Returns the total number of provenance entries recorded for a bottle.

**Parameters:** `bottle-id (uint)`

**Returns** `uint`

---

#### `get-bottle-status`

Returns the numeric status code of a bottle.

**Parameters:** `bottle-id (uint)`

**Returns** `(ok uint)` or `ERR-BOTTLE-NOT-FOUND`

---

#### `get-current-custodian`

Returns the principal that currently holds custody of a bottle.

**Parameters:** `bottle-id (uint)`

**Returns** `(ok principal)` or `ERR-BOTTLE-NOT-FOUND`

---

#### `is-bottle-active`

Returns `true` if the bottle exists and its status is Active (not Consumed or Lost).

**Parameters:** `bottle-id (uint)`

**Returns** `(ok bool)` or `ERR-BOTTLE-NOT-FOUND`

---

#### `get-contract-stats`

Returns aggregate counters for the entire contract.

**Parameters:** none

**Returns** `{ total-bottles: uint, total-certifications: uint, total-transfers: uint, next-bottle-id: uint }`

---

#### `get-contract-owner`

Returns the principal that deployed the contract.

**Parameters:** none

**Returns** `principal`

---

## Error Codes

| Constant | Code | Triggered When |
|---|---|---|
| `ERR-NOT-OWNER` | `u100` | Caller is not the contract owner. |
| `ERR-NOT-AUTHORIZED` | `u101` | Caller lacks the required role (producer, certifier, or producer of this bottle). |
| `ERR-BOTTLE-NOT-FOUND` | `u102` | The specified `bottle-id` does not exist. |
| `ERR-BOTTLE-EXISTS` | `u103` | Attempted to create a duplicate bottle (reserved for future use). |
| `ERR-INVALID-VINTAGE` | `u104` | `vintage-year` is outside the permitted range of 1800–2100. |
| `ERR-INVALID-QUANTITY` | `u105` | `bottle-size-ml`, `total-in-batch`, or `custody-type` is invalid. |
| `ERR-ALREADY-CERTIFIED` | `u106` | This certifier has already certified this bottle. |
| `ERR-NOT-CURRENT-CUSTODIAN` | `u107` | Caller is not the current custodian of the bottle. |
| `ERR-BOTTLE-CONSUMED` | `u108` | The bottle's status is not Active (Consumed or Lost). |
| `ERR-CERTIFIER-EXISTS` | `u109` | A certifier with this principal is already registered. |
| `ERR-CERTIFIER-NOT-FOUND` | `u110` | No certifier record found for the given principal. |
| `ERR-INVALID-SCORE` | `u111` | Certification score exceeds 100. |
| `ERR-INVALID-STRING` | `u112` | A required string parameter is empty. |
| `ERR-TRANSFER-TO-SELF` | `u113` | Transfer target is the same as the current custodian. |

---

## Constants Reference

### Bottle Status

| Constant | Value | Meaning |
|---|---|---|
| `STATUS-ACTIVE` | `u1` | Bottle is in circulation and can be transferred or certified. |
| `STATUS-CONSUMED` | `u2` | Bottle has been opened and consumed. No further actions permitted. |
| `STATUS-LOST` | `u3` | Bottle has been lost, stolen, or destroyed. No further actions permitted. |

### Limits

| Constant | Value | Meaning |
|---|---|---|
| `MAX-PROVENANCE-ENTRIES` | `u50` | Maximum number of custody entries that can be appended to a single bottle's provenance chain. |

---

## Installation

### Prerequisites

- [Clarinet](https://github.com/hirosystems/clarinet) v2.0 or later
- [Node.js](https://nodejs.org/) v18 or later (for test suites)
- [Git](https://git-scm.com/)

### Clone and Initialise

```bash
git clone <repository-url>
cd cellar
clarinet check
```

`clarinet check` parses all Clarity source files and reports any syntax or type errors. A clean output confirms the contract is valid.

### Project Structure

```
cellar/
├── contracts/
│   └── cellar.clar          # Main contract source
├── tests/
│   └── cellar.test.ts       # Clarinet test suite
├── Clarinet.toml            # Project configuration
└── README.md
```

### Clarinet.toml Configuration

Ensure your `Clarinet.toml` declares the contract correctly:

```toml
[project]
name = "cellar"

[contracts.cellar]
path = "contracts/cellar.clar"
```

---

## Running Tests

Start the Clarinet console for interactive exploration:

```bash
clarinet console
```

Run the automated test suite:

```bash
clarinet test
```

Run with verbose output to see individual assertion results:

```bash
clarinet test --watch
```

### Example Console Session

```clarity
;; Register a producer
(contract-call? .cellar register-producer 'ST1PQHQKV0RJXZFY1DGX8MNSNYVE3VGZJSRCBGD7R "Chateau Example" "France")

;; Register a bottle
(contract-call? .cellar register-bottle
  "Chateau Example" "Bordeaux" "Pauillac" "Cabernet Sauvignon"
  u2018 "BATCH-001" u750 u6000 "CE-2018-0001"
  "Rich dark fruit with firm tannins." "Chateau Example Cellars")

;; Query the bottle
(contract-call? .cellar get-bottle u1)

;; Check provenance length
(contract-call? .cellar get-provenance-length u1)

;; Read first provenance entry
(contract-call? .cellar get-provenance-entry u1 u0)
```

---

## Deployment

### Testnet Deployment

1. Configure your deployer wallet in `~/.stacks-cli/config.json` or use environment variables as required by your toolchain.

2. Deploy to the Stacks testnet using Clarinet:

```bash
clarinet deployments generate --testnet
clarinet deployments apply --testnet
```

3. After deployment, confirm the contract is live by querying the owner:

```bash
# Using the Stacks CLI or a block explorer query
stx call_read_only_fn <contract-address> cellar get-contract-owner '' testnet
```

### Mainnet Deployment

1. Audit the contract thoroughly and complete all test coverage before deploying to mainnet.

2. Generate and review the mainnet deployment plan:

```bash
clarinet deployments generate --mainnet
```

3. Review the generated plan in `deployments/default.mainnet-plan.yaml`. Confirm contract addresses, fees, and ordering.

4. Apply the deployment:

```bash
clarinet deployments apply --mainnet
```

5. Record the deployed contract address. The deployer principal becomes `CONTRACT-OWNER` and is the only address that can register producers and manage certifiers.

### Post-Deployment Setup

After deploying, perform the following in order before operational use:

1. **Register at least one producer** using `register-producer` from the contract owner address.
2. **Add at least one certifier** using `add-certifier` from the contract owner address.
3. **Verify contract stats** using `get-contract-stats` to confirm the contract is live and counters are initialised at zero.

---

## Security Considerations

- **The contract owner is set at deploy time** to `tx-sender` and cannot be changed. Use a secure, backed-up wallet for deployment.
- **Provenance entries are append-only.** There is no function to delete or overwrite any provenance or certification record.
- **Status transitions are one-way.** Once a bottle is marked Consumed or Lost it cannot be returned to Active status.
- **The provenance chain is capped at 50 entries per bottle.** Implementations with expected high-frequency transfers should account for this limit in off-chain processes.
- **Certifier uniqueness is enforced per principal.** Rotating a certifier's keys requires adding a new certifier entry via the contract owner.
- **Self-transfers are blocked.** A custodian cannot transfer a bottle to themselves.
- **Vintage year validation** is enforced on-chain (1800–2100). Ensure off-chain UIs enforce the same range to avoid user error.