// SPDX-License-Identifier: UNLICENSED
pragma solidity ^0.8.13;

import {Test} from "forge-std/Test.sol";
import {console} from "forge-std/console.sol";
import {VoteCoin} from "../src/VoteCoin.sol";
import {DAO} from "../src/Dao.sol";

contract DaoTest is Test {
    VoteCoin public votecoin;
	DAO public dao;
	address public alice;
	address public bob;

    function setUp() public {
		alice=address(0x5B38Da6a701c568545dCfcB03FcB875f56beddC4);
		bob=address(0xAb8483F64d9C6d1EcF9b849Ae677dD3315835cb2);

		vm.prank(alice); 
        votecoin=new VoteCoin();

		dao=new DAO(address(votecoin),100000000000000000,1000);
    }

	// test initial votecoin
    function test_balance() public {
        uint balance=votecoin.balanceOf(alice);
        assertEq(balance, 100 * (10**18));
    }

	// test initial dao
	function test_dao_construct() public {
		address token=address(dao.token());
		assertEq(token,address(votecoin));
		assertEq(dao.proposalRatio(),100000000000000000);
		assertEq(dao.proposalVoteNum(),1000);
	}

	// test all flow
	function test_proposal() public {
		// mock time
		uint256 time=block.timestamp;
		uint256 end_time=time+10;

		// approve
		vm.prank(alice);
		votecoin.approve(address(dao), 100*(10**18));
		assertEq(votecoin.allowance(alice, address(dao)),100*(10**18));

		// create proposal
		assertEq(dao.getProposalNumInQueue(),0);
		assertEq(votecoin.balanceOf(alice),votecoin.totalSupply());
		vm.prank(alice);// single time valid
		dao.createProposal("hello", "hello", DAO.ProposalType.ParamsChange, end_time, 9999);
		assertEq(dao.getProposalState(0),uint(DAO.State.Ready));
		assertEq(dao.getProposalNumInQueue(),1);
		assertEq(uint(dao.nowStage()),0);

		// start voting
		dao.nextStage();
		vm.prank(alice);
		dao.makeVote(DAO.VoteType.Accept, 100*(10**18));
		assertEq(votecoin.balanceOf(alice),0);// successfully transfrom token
		assertEq(dao.getProposalNumInQueue(),1);
		assertEq(uint(dao.nowStage()),1);

		// voting ended
		vm.warp(end_time);// force ended
		dao.nextStage();
		assertEq(dao.getProposalNumInQueue(),1);
		assertTrue(uint(dao.nowStage())==2 || uint(dao.nowStage())==3);

		// execute
		dao.nextStage();
		assertEq(dao.getProposalState(0),uint(DAO.State.Exec));
		assertEq(dao.proposalRatio(),9999);// test change valid
		
		// test new loop state
		assertEq(uint(dao.nowStage()),0);
		assertEq(dao.getProposalNumInQueue(),0);
		vm.prank(alice);
		dao.withdrawVote(0);
		assertEq(votecoin.balanceOf(alice), 100 * (10**18));// get back token for vote
	}
}