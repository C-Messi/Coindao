// SPDX-License-Identifier: MIT
pragma solidity ^0.8.0;

import {IERC20} from "./interfaces/IERC20.sol";

contract DAO {
	IERC20 public immutable token;
	uint256 public proposalId;
	uint256 public proposalRatio;
	uint256 public proposalVoteNum;

	// 提案处理队列,按顺序处理
	mapping(uint256 index => uint256) queue;
	Proposal[] public allProposal;
	uint256 st;
	uint256 ed;

	State public nowStage;

	enum ProposalType{
		ParamsChange,
		Appropriation
	}

	enum State {
		Ready,
		Voting,
		VoteSuc,
		VoteFail,
		Exec,
		Expire
	}

	struct Proposal{
		// 用户填写部分
		string title;
		string description;
		address initiator;
		ProposalType protype;
		uint256 start;
		uint256 end;
		uint256 operation;
		// 流程需要用到部分
		uint256 id;
		State state;
	}

	/**
	* @param total all token in this proposal
	* @param accpet uint256
	* @param reject	uint256
	* @param waiver	uint256
	* @param check mapping(address => Vote)
	 */
	struct AllVote{
		uint256 total;
		uint256 accept;
		uint256 reject;
		uint256 waiver;
		
	}

	mapping(uint256 => AllVote) VoteData;
    mapping(uint256 => mapping(address => Vote)) check;

	enum VoteType{
		Accept,
		Reject,
		Waiver
	}

	struct Vote{
		VoteType vote_type;
		uint256 amount;
	}

	modifier NeedProposalRatio(){
		uint256 value=token.balanceOf(msg.sender);
		uint256 user_ratio=value*(10**18)/token.totalSupply();
		require(user_ratio >= proposalRatio,"You don't have the authority");
		_;
	}

	constructor(address _token,uint256 _proposalRatio,uint256 _proposalVoteNum){
		token=IERC20(_token);
		proposalRatio=_proposalRatio;
		proposalVoteNum=_proposalVoteNum;
	}

	function getProposalNumInQueue() public view returns(uint256 size) {
		size=ed-st;
	}

	function getProposalState(uint256 id) public view returns(uint256 state){
		require(id<allProposal.length);
		state=uint(allProposal[id].state);
	} 

	function setProposalRatio(uint256 _proposalRatio) internal  {
		proposalRatio=_proposalRatio;
	}

	function createProposal(string memory _title,string memory _description,ProposalType _protype,uint256 _end,uint256 _operation) external NeedProposalRatio() returns(uint256) {
		Proposal memory _proposal=Proposal({
			title:_title,
			description:_description,
			initiator: msg.sender,
			protype:_protype,
			start:block.timestamp,
			end:_end,
			operation:_operation,
			id: proposalId,
			state: State.Ready
		});
		
		queue[ed]=_proposal.id;
		allProposal.push(_proposal);
		ed++;
		proposalId++;
		return _proposal.id;
	}

	function startVoting() internal returns(bool) {
		uint256 nowtime=block.timestamp;
        Proposal storage _proposal;
		// clear expire
		while(st<ed){
			_proposal=allProposal[queue[st]];
			// find first unexpired
			if(_proposal.end>nowtime && _proposal.state == State.Ready)
				break;
			// record
			_proposal.state=State.Expire;
			delete queue[st];
			st++;
		}

		if(getProposalNumInQueue()<=0)
			return false;
		
		_proposal=allProposal[queue[st]];
		_proposal.state=State.Voting;
		return true;
	}

	function makeVote(VoteType _voteType,uint256 num) external {
		require(st<ed,"empty proposal");

		require(allProposal[queue[st]].state==State.Voting,"No voting state");

		require(num>0 && token.balanceOf(msg.sender)>=num,"You don't have sufficient VoteCoin");

		Proposal memory proposal=allProposal[queue[st]];
		AllVote storage allvote=VoteData[proposal.id];
		Vote storage vote=check[proposal.id][msg.sender];

		require(vote.amount == 0,"you have voted already");

		vote.amount=num;
		vote.vote_type=_voteType;

		allvote.total+=num;
		
		if(_voteType == VoteType.Accept)
			allvote.accept+=num;
		else if(_voteType == VoteType.Reject)
			allvote.reject+=num;
		else 
			allvote.waiver+=num;

		bool suc=token.transferFrom(msg.sender, address(this), num);
		if(!suc)
			revert();
	}

	function getVoteData(uint256 id) public view returns(uint256 total,uint256 accept,uint256 reject,uint256 waiver){
		require( id < allProposal.length,"Not exist");
		require(allProposal[id].state != State.Ready);
		require(allProposal[id].state != State.Expire);

		AllVote memory allvote=VoteData[id];

		total=allvote.total;
		accept=allvote.accept;
		reject=allvote.reject;
		waiver=allvote.waiver;
	}

	function withdrawVote(uint256 id) external {
		require(allProposal[id].state != State.Voting);

		Vote storage vote=check[id][msg.sender];

		require(vote.amount>0);

		uint256 amount=vote.amount;
		vote.amount=0;

		bool suc=token.transfer(msg.sender, amount);
		if(!suc)
			revert();
	}

	function endVoting() internal returns(bool isSuc) {
		require(st<ed,"empty proposal");

		require(allProposal[queue[st]].state==State.Voting,"No voting state");

		require(allProposal[queue[st]].end >= block.timestamp,"The Voting has not ended yet");

		// 如果可以结束,判断成功还是失败
		isSuc=true;
		Proposal storage proposal=allProposal[queue[st]];
		AllVote memory allvote=VoteData[proposal.id];

		// case1, >=10%总票权
		uint256 totalSupply=token.totalSupply();
		if( allvote.total < totalSupply/10 )
			isSuc=false;

		// case2, 赞成数超过一半
		if( allvote.accept < allvote.total/2 )
			isSuc=false;

		if(isSuc){
			proposal.state=State.VoteSuc;
		}else{
			proposal.state=State.VoteFail;
		}
	}

	function executeProposal() internal returns(bool) {
		require(st<ed,"empty proposal");

		require(allProposal[queue[st]].state==State.VoteSuc || allProposal[queue[st]].state==State.VoteFail,"No voting state");

		Proposal storage proposal=allProposal[queue[st]];
		if( proposal.state == State.VoteSuc ){
			// 设置值
		    setProposalRatio(proposal.operation);
		}

		// 提案处理结束,移出队列
		proposal.state=State.Exec;
		delete queue[st];
		st++;

		return true;
	}

	// 统一的外部推进流程入口,交给管理员处理(这里可以使用openzeppelin的AccessControl)
	function nextStage() external {
		if(nowStage == State.Ready){
			bool suc=startVoting();
			if(suc)
				nowStage=State.Voting;
		}else if(nowStage == State.Voting){
			bool isSuc=endVoting();
			if(isSuc)
				nowStage=State.VoteSuc;
			else	
				nowStage=State.VoteFail;
		}else if(nowStage == State.VoteSuc || nowStage == State.VoteFail){
			bool suc=executeProposal();
			if(suc)
				nowStage=State.Ready;// new loop
		}
	}

    function getTimeStamp() external  view returns(uint256) {
        return block.timestamp;
    }

}