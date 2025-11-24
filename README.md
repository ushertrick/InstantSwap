# InstantSwap

## Overview
A cross-chain AMM pool enabling atomic, instant Bitcoin (sBTC) to STX conversions. It provides tokenized liquidity for seamless on-chain asset bridging.

## Technical Specifications
- **Blockchain**: stacks
- **Language**: clarity
- **Framework**: Clarinet

## Prerequisites
- [Clarinet](https://github.com/hirosystems/clarinet) - Clarity development environment
- [Stacks CLI](https://docs.stacks.co/docs/stacks-cli/) - For deployment

## Installation & Setup

1. Clone the repository:
```bash
git clone <repository-url>
cd InstantSwap
```

2. Navigate to the contract directory:
```bash
cd InstantSwap_contract
```

3. Check the contract:
```bash
clarinet check
```

## Project Structure
```
InstantSwap_contract/
├── Clarinet.toml          # Project configuration
├── contracts/             # Smart contract files
├── tests/                 # Test files
└── settings/              # Network settings
```

## Usage

### Testing
Run the test suite:
```bash
clarinet test
```

### Deployment
Deploy to testnet:
```bash
clarinet deploy --testnet
```

## Contract Functions
See the contract file in `contracts/` directory for detailed function documentation.

## Security Considerations
- All functions include proper input validation
- Access controls are implemented where appropriate
- Contract follows Clarity security best practices

## Contributing
1. Fork the repository
2. Create a feature branch
3. Make your changes
4. Add tests
5. Submit a pull request

## License
MIT License
