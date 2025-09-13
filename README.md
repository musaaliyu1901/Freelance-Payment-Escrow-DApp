# 💼 Freelance Payment Escrow DApp

A decentralized escrow system built on Stacks blockchain that enables secure payments between clients and freelancers with built-in dispute resolution.

## 🚀 Features

- 🔒 **Secure Escrow**: Clients lock payments in smart contracts
- ⚡ **Instant Release**: Payments released upon client approval
- 🛡️ **Dispute Resolution**: Arbitrator-based voting system for conflicts
- ⏰ **Deadline Protection**: Automatic refunds after deadline expiration
- 💰 **Fair Arbitration**: Decentralized arbitrator network with fee structure

## 📋 Contract Functions

### 🏗️ Core Escrow Functions

#### `create-escrow`
Creates a new escrow contract between client and freelancer.
```clarity
(contract-call? .freelance-escrow create-escrow freelancer-address amount "Project description" deadline-blocks)
```

#### `release-payment`
Client releases payment to freelancer upon satisfactory completion.
```clarity
(contract-call? .freelance-escrow release-payment escrow-id)
```

#### `refund-client`
Client can claim refund after deadline expires.
```clarity
(contract-call? .freelance-escrow refund-client escrow-id)
```

### ⚖️ Dispute Resolution

#### `create-dispute`
Either party can create a dispute with reasoning.
```clarity
(contract-call? .freelance-escrow create-dispute escrow-id "Dispute reason")
```

#### `vote-dispute`
Arbitrators vote on dispute resolution.
```clarity
(contract-call? .freelance-escrow vote-dispute dispute-id "client")
```

#### `resolve-dispute`
Finalizes dispute based on arbitrator votes.
```clarity
(contract-call? .freelance-escrow resolve-dispute dispute-id)
```

### 👨‍⚖️ Arbitrator Management

#### `add-arbitrator`
Contract owner adds new arbitrator.
```clarity
(contract-call? .freelance-escrow add-arbitrator arbitrator-address)
```

#### `remove-arbitrator`
Contract owner removes arbitrator.
```clarity
(contract-call? .freelance-escrow remove-arbitrator arbitrator-address)
```

## 📖 Read-Only Functions

- `get-escrow`: Retrieve escrow details
- `get-dispute`: Get dispute information
- `get-arbitrator-vote`: Check arbitrator's vote
- `is-arbitrator`: Verify arbitrator status
- `get-escrow-counter`: Current escrow count
- `get-arbitrator-fee`: Current arbitration fee percentage
- `get-contract-balance`: Contract's STX balance

## 🔄 Escrow Lifecycle

1. **Creation** 📝: Client creates escrow with locked STX
2. **Active** ⚡: Freelancer works on project
3. **Completion** ✅: Client releases payment OR deadline expires for refund
4. **Dispute** ⚖️: Either party can dispute (optional)
5. **Resolution** 🎯: Arbitrators vote and funds are distributed

## 💡 Usage Example

```clarity
;; 1. Create escrow (client)
(contract-call? .freelance-escrow create-escrow 'SP2J6ZY48GV1EZ5V2V5RB9MP66SW86PYKKNRV9EJ7 1000000 "Website development" u1440)

;; 2. Release payment (client)
(contract-call? .freelance-escrow release-payment u1)

;; 3. Create dispute if needed
(contract-call? .freelance-escrow create-dispute u1 "Work not completed as specified")

;; 4. Vote on dispute (arbitrator)
(contract-call? .freelance-escrow vote-dispute u1001 "freelancer")

;; 5. Resolve dispute
(contract-call? .freelance-escrow resolve-dispute u1001)
```

## ⚙️ Configuration

- **Arbitrator Fee**: Default 5% (configurable by contract owner)
- **Voting Period**: 144 blocks (~24 hours)
- **Maximum Fee**: 20%

## 🛠️ Development

Built with Clarinet for Stacks blockchain. Deploy using:

```bash
clarinet deploy
```

## 🔐 Security Features

- Only authorized parties can perform actions
- Funds locked in contract until resolution
- Multi-arbitrator voting system
- Deadline-based automatic refunds
- Fee protection with maximum limits

## 📊 Contract States

- `active`: Escrow is live and awaiting completion
- `completed`: Payment released to freelancer
- `refunded`: Payment returned to client
- `disputed`: Under arbitration review
- `resolved-client`: Dispute resolved in favor of client
- `resolved-freelancer`: Dispute resolved in favor of freelancer
```


