// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

/// @title MedianOracle
/// @notice Aggregates reporter samples into one bounded median value.
/// @dev Self-contained single file: no imports, no inheritance, no external calls.
contract MedianOracle {
    /// @notice Inclusive bounds enforced on every submitted sample.
    struct Bounds {
        uint128 min;
        uint128 max;
    }

    /// @notice Last sample stored for a reporter.
    struct Sample {
        uint128 value;
        uint64 timestamp;
    }

    /// @notice Emitted for every accepted report.
    event Reported(address indexed reporter, uint128 value, uint64 timestamp);
    /// @notice Emitted when the owner changes the accepted range.
    event BoundsUpdated(uint128 min, uint128 max);
    /// @notice Emitted when a reporter is whitelisted.
    event ReporterAdded(address indexed reporter);
    /// @notice Emitted when a reporter is removed.
    event ReporterRemoved(address indexed reporter);
    /// @notice Emitted when the freshness window changes.
    event MaxAgeUpdated(uint64 maxAge);
    /// @notice Emitted when the minimum sample count changes.
    event MinReportsUpdated(uint32 minReports);
    /// @notice Emitted on ownership transfer.
    event OwnerUpdated(address indexed previousOwner, address indexed newOwner);

    error NotOwner(address caller);
    error NotReporter(address caller);
    error InvalidBounds(uint128 min, uint128 max);
    error ValueOutOfBounds(uint256 value, uint128 min, uint128 max);
    error InsufficientReports(uint256 available, uint256 required);
    error ZeroAddress();
    error DuplicateReporter(address reporter);
    error UnknownReporter(address reporter);
    error TooManyReporters(uint256 limit);

    /// @notice Hard cap on whitelisted reporters, keeps the median loop bounded.
    uint256 public constant MAX_REPORTERS = 64;

    address public owner;
    Bounds public bounds;
    uint64 public maxAge;
    uint32 public minReports;

    address[] private _reporters;
    mapping(address => uint256) private _reporterIndex;
    mapping(address => Sample) private _samples;

    modifier onlyOwner() {
        if (msg.sender != owner) revert NotOwner(msg.sender);
        _;
    }

    /// @param min_ Lower bound, inclusive.
    /// @param max_ Upper bound, inclusive.
    /// @param maxAge_ Freshness window in seconds.
    /// @param minReports_ Fresh samples required by `median`.
    constructor(uint128 min_, uint128 max_, uint64 maxAge_, uint32 minReports_) {
        if (min_ >= max_) revert InvalidBounds(min_, max_);
        owner = msg.sender;
        bounds = Bounds({min: min_, max: max_});
        maxAge = maxAge_;
        minReports = minReports_;
        emit OwnerUpdated(address(0), msg.sender);
        emit BoundsUpdated(min_, max_);
        emit MaxAgeUpdated(maxAge_);
        emit MinReportsUpdated(minReports_);
    }

    /// @notice Transfers ownership of the oracle.
    function transferOwnership(address next) external onlyOwner {
        if (next == address(0)) revert ZeroAddress();
        emit OwnerUpdated(owner, next);
        owner = next;
    }

    /// @notice Sets the inclusive bounds applied to new reports.
    function setBounds(uint128 min_, uint128 max_) external onlyOwner {
        if (min_ >= max_) revert InvalidBounds(min_, max_);
        bounds = Bounds({min: min_, max: max_});
        emit BoundsUpdated(min_, max_);
    }

    /// @notice Sets how long a sample stays fresh, in seconds.
    function setMaxAge(uint64 maxAge_) external onlyOwner {
        maxAge = maxAge_;
        emit MaxAgeUpdated(maxAge_);
    }

    /// @notice Sets how many fresh samples `median` requires.
    function setMinReports(uint32 minReports_) external onlyOwner {
        minReports = minReports_;
        emit MinReportsUpdated(minReports_);
    }

    /// @notice Whitelists a reporter address.
    function addReporter(address reporter) external onlyOwner {
        if (reporter == address(0)) revert ZeroAddress();
        if (_reporterIndex[reporter] != 0) revert DuplicateReporter(reporter);
        if (_reporters.length >= MAX_REPORTERS) revert TooManyReporters(MAX_REPORTERS);
        _reporters.push(reporter);
        _reporterIndex[reporter] = _reporters.length;
        emit ReporterAdded(reporter);
    }

    /// @notice Removes a reporter, swapping the last entry into its slot.
    function removeReporter(address reporter) external onlyOwner {
        uint256 index = _reporterIndex[reporter];
        if (index == 0) revert UnknownReporter(reporter);
        uint256 last = _reporters.length;
        if (index != last) {
            address moved = _reporters[last - 1];
            _reporters[index - 1] = moved;
            _reporterIndex[moved] = index;
        }
        _reporters.pop();
        delete _reporterIndex[reporter];
        delete _samples[reporter];
        emit ReporterRemoved(reporter);
    }

    /// @notice Stores one sample from a whitelisted reporter.
    /// @dev Values outside the current bounds are rejected, never clamped.
    function report(uint128 value) external {
        if (_reporterIndex[msg.sender] == 0) revert NotReporter(msg.sender);
        Bounds memory b = bounds;
        if (value < b.min || value > b.max) revert ValueOutOfBounds(value, b.min, b.max);
        uint64 now_ = uint64(block.timestamp);
        _samples[msg.sender] = Sample({value: value, timestamp: now_});
        emit Reported(msg.sender, value, now_);
    }

    /// @notice Number of whitelisted reporters.
    function reporterCount() external view returns (uint256) {
        return _reporters.length;
    }

    /// @notice Reporter address at `index`.
    function reporterAt(uint256 index) external view returns (address) {
        return _reporters[index];
    }

    /// @notice True when `account` may submit samples.
    function isReporter(address account) external view returns (bool) {
        return _reporterIndex[account] != 0;
    }

    /// @notice Last stored sample plus its freshness flag.
    function sampleOf(address reporter)
        external
        view
        returns (uint128 value, uint64 timestamp, bool fresh)
    {
        Sample memory s = _samples[reporter];
        return (s.value, s.timestamp, s.timestamp != 0 && _isFresh(s.timestamp));
    }

    /// @notice Values from reporters whose samples are still fresh.
    function freshValues() public view returns (uint256[] memory) {
        return _collectFresh();
    }

    /// @notice Median of the fresh samples, reverting below `minReports`.
    function median() external view returns (uint256) {
        uint256[] memory values = _collectFresh();
        if (values.length < minReports) revert InsufficientReports(values.length, minReports);
        _sort(values);
        return _medianOfSorted(values);
    }

    /// @notice Median of an arbitrary array, exposed for off-chain checks.
    function computeMedian(uint128[] calldata values) external pure returns (uint256) {
        if (values.length == 0) revert InsufficientReports(0, 1);
        uint256[] memory copy = new uint256[](values.length);
        for (uint256 i = 0; i < values.length; i++) {
            copy[i] = uint256(values[i]);
        }
        _sort(copy);
        return _medianOfSorted(copy);
    }

    /// @dev A sample is fresh while `block.timestamp <= timestamp + maxAge`.
    function _isFresh(uint64 timestamp) internal view returns (bool) {
        return block.timestamp <= uint256(timestamp) + uint256(maxAge);
    }

    /// @dev Two passes so the returned array is exactly sized.
    function _collectFresh() internal view returns (uint256[] memory values) {
        uint256 total = _reporters.length;
        uint256 count;
        for (uint256 i = 0; i < total; i++) {
            Sample memory s = _samples[_reporters[i]];
            if (s.timestamp != 0 && _isFresh(s.timestamp)) count++;
        }
        values = new uint256[](count);
        uint256 cursor;
        for (uint256 i = 0; i < total; i++) {
            Sample memory s = _samples[_reporters[i]];
            if (s.timestamp != 0 && _isFresh(s.timestamp)) {
                values[cursor] = uint256(s.value);
                cursor++;
            }
        }
    }

    /// @dev Insertion sort; MAX_REPORTERS bounds the worst case.
    function _sort(uint256[] memory values) internal pure {
        for (uint256 i = 1; i < values.length; i++) {
            uint256 key = values[i];
            uint256 j = i;
            while (j > 0 && values[j - 1] > key) {
                values[j] = values[j - 1];
                j--;
            }
            values[j] = key;
        }
    }

    /// @dev Even counts average the two middle values with integer division.
    function _medianOfSorted(uint256[] memory values) internal pure returns (uint256) {
        uint256 n = values.length;
        if (n % 2 == 1) return values[n / 2];
        return (values[n / 2 - 1] + values[n / 2]) / 2;
    }
}
