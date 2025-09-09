# Decentralized Cloud Storage Network

A decentralized cloud storage network built on the Stacks blockchain using Clarity smart contracts.

## Overview

This platform provides a secure, decentralized storage solution where users can store files across a distributed network of storage providers, with built-in incentive mechanisms and file validation.

## Smart Contracts

### 1. File Validator Contract (`file-validator.clar`)
- **Purpose**: File integrity and validation management
- **Key Features**:
  - File hash verification and integrity checking
  - Storage provider validation and reputation tracking
  - Decentralized file verification mechanisms
  - Redundancy and availability monitoring

### 2. Storage Token Contract (`storage-token.clar`)
- **Purpose**: Token-based incentive system for storage providers
- **Key Features**:
  - Storage provider reward distribution
  - Token-based payment for storage services
  - Staking mechanisms for storage providers
  - Automated reward calculations based on performance

## Getting Started

```bash
git clone https://github.com/woodsalex055/decentralized-cloud-storage-network.git
cd decentralized-cloud-storage-network
npm install
clarinet test
```

## Technical Specifications

- **Platform**: Stacks Blockchain
- **Language**: Clarity Smart Contracts
- **Features**: Decentralized storage, file validation, token incentives

## Architecture

The system consists of a two-layer approach:
1. **File Validation Layer**: Ensures file integrity and manages storage provider reputation
2. **Token Incentive Layer**: Provides economic incentives for storage providers and users

## License

MIT License - see LICENSE file for details.
